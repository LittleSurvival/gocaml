open Ast
open Lexer
open Diagnostic

type state = {
  lexer : Lexer.t;
  mutable token : Lexer.token;
  mutable depth : int;
}

let bump p = p.token <- Lexer.next p.lexer
let here p = p.token.at
let is p sym = p.token.it = Symbol sym
let eat p sym = if is p sym then (bump p; true) else false

let unexpected p wanted =
  let got = match p.token.it with
    | Eof -> "end of input"
    | Number _ -> "integer"
    | RuneLit _ -> "rune"
    | StringLit _ -> "string"
    | Ident id | Symbol id -> "'" ^ id ^ "'"
  in
  error (here p) "expected %s, found %s" wanted got

let need p sym = if not (eat p sym) then unexpected p ("'" ^ sym ^ "'")

let ident p =
  match p.token with
  | {it=Ident it; at} -> bump p; {it; at}
  | _ -> unexpected p "identifier"

(* Bound the nesting of both the grammar and the resulting tree. Even an
   iterative parser can create a deep tree from long left-associative chains. *)
let nested p f =
  if p.depth >= 1024 then error (here p) "syntax nesting limit exceeded";
  p.depth <- p.depth + 1;
  let x = f p in
  p.depth <- p.depth - 1;
  x

let nonempty_list p item =
  let rec loop items =
    let item = item p in
    if eat p "," then loop (item::items) else List.rev (item::items)
  in
  loop []

(* Argument and parameter lists alone permit a trailing comma. *)
let parenthesized_list p item =
  need p "(";
  let rec loop acc =
    if eat p ")" then List.rev acc
    else
      let v = item p in
      if eat p "," then loop (v::acc)
      else (need p ")"; List.rev (v::acc))
  in
  loop []

let precedence = function
  | "||" -> 1
  | "&&" -> 2
  | "==" | "!=" | "<" | "<=" | ">" | ">=" -> 3
  | "+" | "-" | "|" | "^" -> 4
  | "*" | "/" | "%" | "<<" | ">>" | "&" | "&^" -> 5
  | _ -> 0

let rec expression p = nested p (binary 1)
and binary minimum p =
  let rec loop left =
    match p.token.it with
    | Symbol op when precedence op >= minimum ->
        let at = here p in
        bump p;
        let right = binary (precedence op + 1) p in
        nested p (fun _ -> loop {at;it=Binary (op,left,right)})
    | _ -> left
  in
  loop (unary p)
and unary p =
  let at = here p in
  match p.token.it with
  | Symbol (("+" | "-" | "!" | "^") as op) ->
      bump p;
      let arg = nested p unary in
      {at;it=Unary (op,arg)}
  | Symbol ("&" | "*" | "<-") -> error at "pointer and channel operations are not supported"
  | _ -> postfix p (atom p)
and atom p =
  let at = here p in
  let it = match p.token.it with
    | Ident x -> bump p; Name x
    | Number n -> bump p; Int n
    | RuneLit r -> bump p; Rune r
    | StringLit s -> bump p; String s
    | Symbol "(" ->
        bump p;
        let x = expression p in
        need p ")";
        Paren x
    | Symbol "func" -> error at "function literals are not supported"
    | _ -> unexpected p "expression"
  in
  {at; it}
and postfix p e =
  let at = e.at in
  match p.token.it with
  | Symbol "(" ->
      let args = parenthesized_list p expression in
      nested p (fun p -> postfix p {at;it=Call (e,args)})
  | Symbol "." ->
      bump p;
      let field = ident p in
      nested p (fun p -> postfix p {at;it=Selector (e,field)})
  | Symbol "[" ->
      bump p;
      let first = if is p ":" then None else Some (expression p) in
      let operation =
        if eat p ":" then (
          let last = if is p "]" then None else Some (expression p) in
          if is p ":" then error (here p) "three-index slices are not supported";
          Slice (e,first,last)
        ) else match first with
          | Some index -> Index (e,index)
          | None -> unexpected p "index"
      in
      need p "]";
      nested p (fun p -> postfix p {at;it=operation})
  | _ -> e

let expressions p = nonempty_list p expression

let rec parse_type p =
  if eat p "(" then (
    let t = nested p parse_type in
    need p ")";
    t
  ) else ident p

let starts_type p =
  match p.token.it with Ident _ | Symbol "(" -> true | _ -> false

(* After the first bare identifier, a comma may separate parameter names
   or unnamed types. An explicitly named parameter resolves this for the
   entire list. Distribute its type to preceding names from right to left. *)
let parameters p =
  let param p =
    if is p "..." then error (here p) "variadic parameters are not supported";
    if is p "(" then None, Some (parse_type p)
    else
      let first = ident p in
      if starts_type p then Some first, Some (parse_type p)
      else Some first, None
  in
  let items = parenthesized_list p param in
  let named = List.exists (function Some _, Some _ -> true | _ -> false) items in
  let rec resolve current acc = function
    | [] -> acc
    | (Some name, Some typ)::rest ->
        resolve (Some typ) ((Some name,typ)::acc) rest
    | (Some id,None)::rest when named ->
        (match current with
         | None -> error id.at "mixed named and unnamed parameters"
         | Some typ -> resolve current ((Some id,typ)::acc) rest)
    | (None,Some id)::_ when named -> error id.at "mixed named and unnamed parameters"
    | ((Some typ,None) | (None,Some typ))::rest -> resolve None ((None,typ)::acc) rest
    | (None,None)::_ -> unexpected p "parameter type"
  in
  resolve None [] (List.rev items)

let group p spec =
  if not (eat p "(") then [spec 0 None]
  else
    let rec loop n items =
      if eat p ")" then List.rev items
      else (
        let previous = match items with [] -> None | v::_ -> Some v in
        let v = spec n previous in
        if not (is p ")") then need p ";";
        loop (n+1) (v::items)
      )
    in
    loop 0 []

let declarations p =
  let const = eat p "const" in
  if not const then need p "var";
  group p (fun index previous ->
    let names = nonempty_list p ident in
    let annotation = if starts_type p then Some (parse_type p) else None in
    let iota = if const then Some index else None in
    if eat p "=" then
      let values = expressions p in
      {names;annotation;values;iota}
    else
      match const, annotation, previous with
      | false, Some _, _ -> {names;annotation;values=[];iota}
      | true, None, Some prev -> {prev with names;iota}
      | true, _, _ -> unexpected p "constant initializer"
      | _ -> unexpected p "type or initializer")

type simple = Ordinary of stmt | RangeClause of expr list * string * expr

let simple ~allow_range p =
  let at = here p in
  let ordinary it = Ordinary {at;it} in
  if allow_range && eat p "range" then RangeClause ([], "", expression p)
  else
    let left = expressions p in
    match p.token.it, left with
    | Symbol (("++" | "--") as op), [x] -> bump p; ordinary (Inc (x,op))
    | Symbol (("=" | ":=" | "+=" | "-=" | "*=" | "/=" | "%=" | "&=" | "|="
                | "^=" | "<<=" | ">>=" | "&^=") as op), _ ->
        bump p;
        if op = ":=" then List.iter
          (function {it=Name _;_} -> () | e -> error e.at "expected name before ':='") left;
        let compound = op <> "=" && op <> ":=" in
        if allow_range && not compound && eat p "range" then (
          if List.length left > 2 then error at "too many range variables";
          RangeClause (left,op,expression p)
        ) else (
          let right = expressions p in
          if compound && (List.length left <> 1 || List.length right <> 1) then
            error at "compound assignment requires a single operand on each side";
          ordinary (Assign (left,op,right))
        )
    | _, [x] -> ordinary (Expr x)
    | _ -> unexpected p "assignment"

let simple_stmt p =
  match simple ~allow_range:false p with
  | Ordinary s -> s
  | RangeClause _ -> error (here p) "'range' requires a for statement"

let condition = function
  | {it=Expr e; _} -> e
  | s -> error s.at "expected a condition, found a statement"

let header p =
  let value () = if is p "{" then None else Some (expression p) in
  if is p "{" then None, None
  else if eat p ";" then None, value ()
  else
    let s = simple_stmt p in
    if eat p ";" then Some s, value () else None, Some (condition s)

let rec statement_list ~in_switch p =
  let rec loop acc =
    if is p "}" || (in_switch && (is p "case" || is p "default")) then List.rev acc
    else if p.token.it = Eof then unexpected p "'}'"
    else (
      let s = nested p statement in
      if not (is p "}") then need p ";";
      loop (s::acc)
    )
  in
  loop []
and block p =
  need p "{";
  let body = statement_list ~in_switch:false p in
  need p "}";
  body
and statement p =
  let at = here p in
  let stmt it = {at;it} in
  match p.token.it with
  | Symbol ";" -> stmt Empty
  | Symbol ("var" | "const") -> stmt (Decl (declarations p))
  | Symbol "{" -> stmt (Block (block p))
  | Symbol "return" ->
      bump p;
      let values = if is p ";" || is p "}" then [] else expressions p in
      stmt (Return values)
  | Symbol "break" -> bump p; stmt Break
  | Symbol "continue" -> bump p; stmt Continue
  | Symbol "fallthrough" -> bump p; stmt Fallthrough
  | Symbol "if" -> bump p; stmt (if_stmt p)
  | Symbol "for" -> bump p; stmt (for_stmt p)
  | Symbol "switch" -> bump p; stmt (switch_stmt p)
  | Symbol (("goto" | "defer" | "go" | "select" | "type") as k) ->
      error at "'%s' is not supported" k
  | _ -> simple_stmt p
and if_stmt p =
  let init, tag = header p in
  let cond = match tag with Some e -> e | None -> unexpected p "if condition" in
  let yes = block p in
  let no =
    if not (eat p "else") then []
    else if is p "if" then [nested p statement]
    else block p
  in
  If (init,cond,yes,no)
and switch_stmt p =
  let init, tag = header p in
  need p "{";
  let rec clauses seen_default acc =
    if eat p "}" then List.rev acc
    else (
      let at = here p in
      let tests =
        if eat p "case" then Some (expressions p)
        else if eat p "default" then (
          if seen_default then error at "multiple defaults in switch";
          None
        ) else unexpected p "'case', 'default' or '}'"
      in
      need p ":";
      let body = statement_list ~in_switch:true p in
      clauses (seen_default || tests = None) ((tests,body)::acc)
    )
  in
  Switch (init,tag,clauses false [])
and for_stmt p =
  let clause init =
    let cond = if is p ";" then None else Some (expression p) in
    need p ";";
    let post = if is p "{" then None else Some (simple_stmt p) in
    (match post with
     | Some {at;it=Assign (_,":=",_)} -> error at "declaration in for post statement"
     | _ -> ());
    For (init,cond,post,block p)
  in
  if is p "{" then For (None,None,None,block p)
  else if eat p ";" then clause None
  else
    match simple ~allow_range:true p with
    | RangeClause (lhs,op,e) -> Range (lhs,op,e,block p)
    | Ordinary init when eat p ";" -> clause (Some init)
    | Ordinary s ->
        let cond = condition s in
        For (None,Some cond,None,block p)

let function_decl p =
  need p "func";
  if is p "(" then error (here p) "methods are not supported";
  let name = ident p in
  if is p "[" then error (here p) "type parameters are not supported";
  let params = parameters p in
  let results =
    if is p "(" then parameters p
    else if starts_type p then [None,parse_type p]
    else []
  in
  let body = block p in
  {name;params;results;body}

let import_decl p =
  need p "import";
  group p (fun _ _ ->
    let alias = match p.token.it with
      | Ident _ -> Some (ident p)
      | Symbol "." -> error (here p) "dot imports are not supported"
      | _ -> None
    in
    match p.token with
    | {it=StringLit it;at} -> bump p; alias, {it;at}
    | _ -> unexpected p "import path")

let parse file source =
  let lexer = Lexer.create file source in
  let p = {lexer;token=Lexer.next lexer;depth=0} in
  need p "package";
  let package = ident p in
  if package.it = "_" then error package.at "invalid package name '_'";
  need p ";";
  let rec imports acc =
    if not (is p "import") then List.rev acc
    else (
      let paths = import_decl p in
      need p ";";
      imports (List.rev_append paths acc)
    )
  in
  let imports = imports [] in
  let rec top globals funcs =
    match p.token.it with
    | Eof -> {package;imports;globals=List.rev globals;funcs=List.rev funcs}
    | Symbol ("const" | "var") ->
        let bindings = declarations p in
        need p ";";
        top (List.rev_append bindings globals) funcs
    | Symbol "func" ->
        let f = function_decl p in
        need p ";";
        top globals (f::funcs)
    | Symbol "type" -> error (here p) "type declarations are not supported"
    | Symbol "import" -> error (here p) "imports must precede declarations"
    | _ -> unexpected p "top-level declaration"
  in
  top [] []
