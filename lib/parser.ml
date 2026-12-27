open Ast
open Lexer
open Diagnostic

type state = {
  lexer : Lexer.t;
  signed_literals : bool;
  mutable token : Lexer.token;
  mutable depth : int;
  mutable named_literals : bool;
  mutable braces : int;
  mutable errors : (loc * string) list;
}

(* Lexer errors are terminal: there may be no token to synchronize on. *)
exception Abort of loc * string

let bump p =
  (match p.token.it with
   | Symbol "{" -> p.braces <- p.braces + 1
   | Symbol "}" -> p.braces <- max 0 (p.braces - 1)
   | _ -> ());
  match Lexer.next p.lexer with
  | tok -> p.token <- tok
  | exception Error (at,msg) -> raise (Abort (at,msg))
let here p = p.token.at
let is p sym = p.token.it = Symbol sym
let eat p sym = if is p sym then (bump p; true) else false

let unexpected p wanted =
  let got = match p.token.it with
    | Eof -> "end of input"
    | Number _ -> "integer"
    | FloatLit _ -> "float"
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

(* At the outer level of an if/for/switch header the brace after an
   identifier opens the block, not a composite literal. Inside explicit
   delimiters (T{}, f(T{}), a[T{}[0]]) literals are unambiguous again. *)
let with_literals enabled p f =
  let previous = p.named_literals in
  p.named_literals <- enabled;
  let result = f p in
  p.named_literals <- previous;
  result

let nonempty_list p item =
  let rec loop items =
    let item = item p in
    if eat p "," then loop (item::items) else List.rev (item::items)
  in
  loop []

(* Argument, parameter and literal element lists permit a trailing comma. *)
let delimited_list p opening closing item =
  need p opening;
  let rec loop acc =
    if eat p closing then List.rev acc
    else
      let v = item p in
      if eat p "," then loop (v::acc)
      else (need p closing; List.rev (v::acc))
  in
  loop []

let parenthesized_list p item = delimited_list p "(" ")" item

let precedence = function
  | "||" -> 1
  | "&&" -> 2
  | "==" | "!=" | "<" | "<=" | ">" | ">=" -> 3
  | "+" | "-" | "|" | "^" -> 4
  | "*" | "/" | "%" | "<<" | ">>" | "&" | "&^" -> 5
  | _ -> 0

type extent = Fixed of expr | Inferred | Unsized

(* A named type's underlying shape is only known after name resolution. *)
type literal_context = Sequence of typ | Fields | Entries of typ * typ | Unresolved

let literal_context = function
  | Array (_,elem) | SliceType elem -> Sequence elem
  | Map (_,key,value) -> Entries (key,value)
  | Struct _ -> Fields
  | Named _ | Qualified _ | Pointer _ -> Unresolved

type simple = Ordinary of stmt | RangeClause of expr list * string * expr

let starts_type p =
  match p.token.it with Ident _ | Symbol ("(" | "[" | "struct" | "map" | "*") -> true | _ -> false

let condition = function
  | {it=Expr e; _} -> e
  | s -> error s.at "expected a condition, found a statement"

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

(* Resume after the next separator at the original block depth. A closing
   brace or case marker belongs to the enclosing production. Every path
   either consumes input or leaves a token that terminates the caller. *)
let recover p ~in_switch parse_one =
  let depth = p.depth and literals = p.named_literals and braces = p.braces in
  let rec sync () =
    match p.token.it with
    | Eof -> ()
    | Symbol ";" when p.braces <= braces -> bump p
    | Symbol "}" when braces > 0 && p.braces <= braces -> ()
    | Symbol ("case" | "default") when in_switch && p.braces = braces -> ()
    | _ -> bump p; sync ()
  in
  match parse_one () with
  | result -> Some result
  | exception Error (at,msg) ->
      if List.length p.errors >= 9 then raise (Abort (at,msg));
      p.errors <- (at,msg)::p.errors;
      p.depth <- depth;
      p.named_literals <- literals;
      sync ();
      None

let rec expression p = nested p (binary 1)
and inner_expression p = with_literals true p expression
and elements ?(context=Unresolved) p =
  (* A bare LiteralValue is an element or map key, never an operand. This
     also keeps postfix operations off the closing brace of an elision. *)
  let component child p =
    if is p "{" && context <> Fields then (
      let at = here p in
      let items = nested p (elements ~context:child) in
      {at;it=ElidedLit items}
    ) else inner_expression p
  in
  let leading,trailing = match context with
    | Sequence t -> let child = literal_context t in child,child
    | Entries (k,v) -> literal_context k,literal_context v
    | Fields | Unresolved -> Unresolved,Unresolved
  in
  let item p =
    let first = component leading p in
    let keyed = eat p ":" in
    (match first.it,context,keyed with
     | ElidedLit _,Sequence _,true -> error first.at "array or slice index must be an expression"
     | ElidedLit _,Entries _,false -> error first.at "map literal requires a key and value"
     | _ -> ());
    if keyed then Some first, component trailing p else None, first
  in
  delimited_list p "{" "}" item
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
and unary ?(negative=false) p =
  let at = here p in
  match p.token.it with
  | Symbol (("+" | "-" | "!" | "^" | "&" | "*") as op) ->
      bump p;
      let arg = nested p (unary ~negative:(op="-")) in
      {at;it=Unary (op,arg)}
  | Symbol "<-" -> error at "channel operations are not supported"
  | Number n when p.signed_literals && not (Z.fits_int64 (if negative then Z.neg n else n)) ->
      error at "integer literal outside the signed 64-bit range"
  | _ -> postfix p (atom p)
and atom p =
  let at = here p in
  let it = match p.token.it with
    | Ident x ->
        bump p;
        if p.named_literals && is p "{" then NamedLit ({at;it=x}, elements p)
        else Name x
    | Number n -> bump p; Int n
    | FloatLit text -> bump p; Float text
    | RuneLit r -> bump p; Rune r
    | StringLit s -> bump p; String s
    | Symbol "(" ->
        bump p;
        let x = inner_expression p in
        need p ")";
        Paren x
    | Symbol "[" ->
        let extent, typ = sequence_head p in
        if is p "{" then (
          let items = elements ~context:(Sequence typ) p in
          match extent with
          | Fixed n -> ArrayLit (Some n,typ,items)
          | Inferred -> ArrayLit (None,typ,items)
          | Unsized -> SliceLit (typ,items)
        ) else if is p "(" || is p ")" || is p "," then
          TypeExpr (sequence_type at extent typ)
        else unexpected p "composite literal or type conversion"
    | Symbol "struct" ->
        let typ = struct_type p in
        if is p "{" then StructLit (typ,elements ~context:Fields p)
        else if is p "(" || is p ")" || is p "," then TypeExpr typ
        else unexpected p "struct literal or type conversion"
    | Symbol "map" ->
        let typ = map_type p in
        if is p "{" then MapLit (typ,elements ~context:(literal_context typ) p)
        else if is p "(" || is p ")" || is p "," then TypeExpr typ
        else unexpected p "map literal or type conversion"
    | Symbol "func" ->
        bump p;
        FuncLit (function_body p {at;it="func"} None)
    | _ -> unexpected p "expression"
  in
  {at; it}
and postfix p e =
  let at = e.at in
  match p.token.it with
  | Symbol "(" ->
      let spread = ref false in
      let args = parenthesized_list p (fun p ->
        if !spread then error (here p) "argument after '...'";
        let x = inner_expression p in
        if eat p "..." then (spread := true; {at=x.at;it=Spread x}) else x)
      in
      nested p (fun p -> postfix p {at;it=Call (e,args)})
  | Symbol "." ->
      bump p;
      let field = ident p in
      let it = match e.it with
        | Name x when p.named_literals && is p "{" ->
            StructLit (Qualified ({at;it=x},field),elements p)
        | _ -> Selector (e,field) in
      nested p (fun p -> postfix p {at;it})
  | Symbol "[" ->
      bump p;
      let first = if is p ":" then None else Some (inner_expression p) in
      let operation =
        if eat p ":" then (
          if is p "]" then Slice (e,first,None)
          else
            let last = inner_expression p in
            if eat p ":" then FullSlice (e,first,last,inner_expression p)
            else Slice (e,first,Some last)
        ) else match first with
          | Some index -> Index (e,index)
          | None -> unexpected p "index"
      in
      need p "]";
      nested p (fun p -> postfix p {at;it=operation})
  | _ -> e

and sequence_head p =
  need p "[";
  let extent =
    if is p "]" then Unsized
    else if eat p "..." then Inferred
    else Fixed (inner_expression p)
  in
  need p "]";
  extent, nested p parse_type
and sequence_type at extent elem =
  match extent with
  | Unsized -> SliceType elem
  | Fixed length -> Array (length,elem)
  | Inferred -> error at "inferred array length requires a literal"
and struct_type p =
  let at = here p in
  need p "struct";
  need p "{";
  let rec fields acc =
    if eat p "}" then Struct (at,List.rev acc)
    else (
      let field_at = here p in
      if is p "*" then error field_at "embedded fields are not supported";
      let names = nonempty_list p ident in
      if is p "}" || is p ";" || is p "." then
        error field_at "expected field type; embedded fields are not supported";
      let typ = nested p parse_type in
      (match p.token.it with
       | StringLit _ -> error (here p) "struct tags are not supported"
       | _ -> ());
      if not (is p "}") then need p ";";
      fields ((names,typ)::acc)
    )
  in
  fields []
and map_type p =
  let at = here p in
  need p "map";
  need p "[";
  let key = nested p parse_type in
  need p "]";
  let value = nested p parse_type in
  Map (at,key,value)
and parse_type p =
  if eat p "(" then (
    let t = nested p parse_type in
    need p ")";
    t
  ) else if is p "[" then (
    let at = here p in
    let extent,typ = sequence_head p in
    sequence_type at extent typ
  ) else if is p "struct" then struct_type p
  else if is p "map" then map_type p
  else if is p "*" then (
    let at = here p in bump p;
    Pointer (at,nested p parse_type))
  else
    let first = ident p in
    if eat p "." then Qualified (first,ident p) else Named first

and expressions p = nonempty_list p expression

(* After the first bare identifier, a comma may separate parameter names
   or unnamed types. An explicitly named parameter resolves this for the
   entire list. Distribute its type to preceding names from right to left. *)
and parameters p =
  let param p =
    if is p "..." then error (here p) "variadic parameters are not supported";
    match p.token.it with
    | Ident _ ->
        let first = ident p in
        if is p "..." then error (here p) "variadic parameters are not supported";
        if eat p "." then None, Some (Qualified (first,ident p))
        else if starts_type p then Some first, Some (parse_type p)
        else Some first, None
    | _ -> None, Some (parse_type p)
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
    | (None,Some typ)::_ when named ->
        let rec location = function
          | Named id | Qualified (id,_) -> id.at
          | Array (length,_) -> length.at
          | SliceType elem -> location elem
          | Pointer (at,_) | Struct (at,_) | Map (at,_,_) -> at
        in
        error (location typ) "mixed named and unnamed parameters"
    | (Some id,None)::rest -> resolve None ((None,Named id)::acc) rest
    | (None,Some typ)::rest -> resolve None ((None,typ)::acc) rest
    | (None,None)::_ -> unexpected p "parameter type"
  in
  resolve None [] (List.rev items)

and aliases p =
  need p "type";
  group p (fun _ _ ->
    let name = ident p in
    let alias = eat p "=" in
    name, alias, parse_type p)

and declarations p =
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

and simple ~allow_range p =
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

and simple_stmt p =
  match simple ~allow_range:false p with
  | Ordinary s -> s
  | RangeClause _ -> error (here p) "'range' requires a for statement"

and header p = with_literals false p (fun p ->
  let value () = if is p "{" then None else Some (expression p) in
  if is p "{" then None, None
  else if eat p ";" then None, value ()
  else
    let s = simple_stmt p in
    if eat p ";" then Some s, value () else None, Some (condition s))

and statement_list ~in_switch p =
  let rec loop acc =
    if is p "}" || (in_switch && (is p "case" || is p "default")) then List.rev acc
    else if p.token.it = Eof then unexpected p "'}'"
    else (
      let next = recover p ~in_switch (fun () ->
        let s = nested p statement in
        if not (is p "}") then need p ";";
        s)
      in
      loop (match next with Some s -> s::acc | None -> acc)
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
  | Symbol "type" -> stmt (TypeAlias (aliases p))
  | Symbol "{" -> stmt (Block (block p))
  | Symbol "return" ->
      bump p;
      let values = if is p ";" || is p "}" then [] else expressions p in
      stmt (Return values)
  | Symbol (("break" | "continue") as op) ->
      bump p;
      let label = match p.token.it with Ident _ -> Some (ident p) | _ -> None in
      stmt (if op = "break" then Break label else Continue label)
  | Symbol "fallthrough" -> bump p; stmt Fallthrough
  | Symbol "if" -> bump p; stmt (if_stmt p)
  | Symbol "for" ->
      bump p;
      let loop = with_literals false p for_header in
      stmt (loop (block p))
  | Symbol "switch" -> bump p; stmt (switch_stmt p)
  | Symbol (("goto" | "defer" | "go" | "select") as k) ->
      error at "'%s' is not supported" k
  | _ ->
      let s = simple_stmt p in
      match s.it with
      | Expr {it=Name name;_} when eat p ":" ->
          (* A semicolon can be omitted before '}', so a trailing label
             there has an implicit empty statement. Case clauses require
             a statement or an explicit semicolon after the label. *)
          let body = if is p "}" then {at=here p;it=Empty} else nested p statement in
          stmt (Label ({at;it=name},body))
      | _ -> s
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
and for_header p =
  let clause init =
    let cond = if is p ";" then None else Some (expression p) in
    need p ";";
    let post = if is p "{" then None else Some (simple_stmt p) in
    (match post with
     | Some {at;it=Assign (_,":=",_)} -> error at "declaration in for post statement"
     | _ -> ());
    fun body -> For (init,cond,post,body)
  in
  if is p "{" then (fun body -> For (None,None,None,body))
  else if eat p ";" then clause None
  else
    match simple ~allow_range:true p with
    | RangeClause (lhs,op,e) -> (fun body -> Range (lhs,op,e,body))
    | Ordinary init when eat p ";" -> clause (Some init)
    | Ordinary s ->
        let cond = condition s in
        fun body -> For (None,Some cond,None,body)

and function_body p name receiver =
  let params = parameters p in
  let results =
    if is p "(" then parameters p
    else if starts_type p then [None,parse_type p]
    else []
  in
  let body = with_literals true p block in
  {name;receiver;params;results;body}

let function_decl p =
  need p "func";
  let receiver =
    if not (is p "(") then None
    else
      let at = here p in
      match parameters p with
      | [_,Pointer (at,_)] -> error at "pointer receivers are not supported"
      | [param] -> Some param
      | _ -> error at "method requires exactly one receiver"
  in
  let name = ident p in
  if is p "[" then error (here p) "type parameters are not supported";
  function_body p name receiver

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

let parse_file p =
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
  let rec top types globals funcs =
    let declaration () =
      let result = match p.token.it with
        | Symbol ("const" | "var") ->
            let bindings = declarations p in
            types, List.rev_append bindings globals, funcs
        | Symbol "func" ->
            let f = function_decl p in
            types, globals, f::funcs
        | Symbol "type" ->
            let group = aliases p in
            List.rev_append group types, globals, funcs
        | Symbol "import" -> error (here p) "imports must precede declarations"
        | _ -> unexpected p "top-level declaration"
      in
      need p ";";
      result
    in
    if p.token.it = Eof then
      {package;imports;aliases=List.rev types;globals=List.rev globals;funcs=List.rev funcs}
    else match recover p ~in_switch:false declaration with
      | Some (ts,gs,fs) -> top ts gs fs
      | None -> top types globals funcs
  in
  top [] [] []

(* Partial trees are never exposed. The CLI can report all diagnostics while
   single-error callers retain the exception-based interface. *)
(* Mini Go limits integer literals during parsing. The regular Go path
   keeps arbitrary-precision constants until their type is known. *)
let parse_all ?(signed_literals=false) file source =
  let start () =
    let lexer = Lexer.create file source in
    {lexer; signed_literals; token=Lexer.next lexer; depth=0; named_literals=true; braces=0; errors=[]}
  in
  match start () with
  | exception Error (at,msg) -> Result.Error [at,msg]
  | p ->
      match parse_file p with
      | tree when p.errors = [] -> Result.Ok tree
      | _ -> Result.Error (List.rev p.errors)
      | exception (Error (at,msg) | Abort (at,msg)) ->
          Result.Error (List.rev ((at,msg)::p.errors))

let parse file source =
  match parse_all file source with
  | Ok tree -> tree
  | Result.Error ((at,msg)::_) -> raise (Error (at,msg))
  | Result.Error [] -> invalid_arg "parse failure without a diagnostic"
