open Ast
open Diagnostic
open Scope

type initialization = {
  at : loc;
  vars : I.var list;
  code : I.stmt;
  dependencies : dependency list
}

(* Go repeatedly selects the earliest declaration whose dependencies are all
   initialized. A plain depth-first traversal changes visible side effects. *)
let order actions functions =
  let initialized = Hashtbl.create 32 in
  let dependencies deps =
    let seen = Hashtbl.create 16 in
    let rec visit acc = function
      | Global id -> id::acc
      | Calls fn when Hashtbl.mem seen fn -> acc
      | Calls fn ->
          Hashtbl.add seen fn ();
          List.fold_left visit acc (Hashtbl.find functions fn) in
    List.fold_left visit [] deps in
  let pending = List.map (fun a -> a,dependencies a.dependencies) actions in
  let rec choose acc skipped = function
    | [] ->
        (match skipped with
         | [] -> List.rev acc
         | (a,_)::_ -> error a.at "package initialization cycle")
    | (a,deps)::rest when List.for_all (Hashtbl.mem initialized) deps ->
        List.iter (fun v -> Hashtbl.add initialized v.I.id ()) a.vars;
        choose (a.code::acc) [] (List.rev_append skipped rest)
    | pair::rest -> choose acc (pair::skipped) rest in
  choose [] [] pending

let register_variable c package (b:Ast.binding) =
  let job = lazy (
    let c = {c with deps=ref []} in
    let types,rhs = Expression.init_values c b in
    let vars = List.map (fun ty -> fresh c ty true) types in
    let code = I.Set(List.map Option.some vars,rhs) in
    {at=(List.hd b.names).at; vars; code; dependencies= !(c.deps)}) in
  List.iteri (fun i id ->
    define package id (lazy (Variable (List.nth (Lazy.force job).vars i)))) b.names;
  job

let register main c package constants variables (b:Ast.binding) =
  let at = (List.hd b.names).at in
  List.iter (fun id ->
    if id.it="init" || (main && id.it="main") then error id.at "invalid package declaration of %s" id.it)
    b.names;
  match b.iota with
  | Some _ ->
      arity at (List.length b.names) (List.length b.values);
      List.iter2 (fun id e ->
        let v = lazy (Constant (Expression.const_value c b e)) in
        define package id v;
        constants := v :: !constants) b.names b.values
  | None ->
      let add b = variables := register_variable c package b :: !variables in
      if List.length b.names = List.length b.values then
        List.iter2 (fun id e -> add {b with names=[id]; values=[e]}) b.names b.values
      else add b

let compile_function c fn sg =
  let c = nested {c with deps=ref []; locals=ref []; results=sg.outputs;
                          labels=Hashtbl.create 8; breaks=Hashtbl.create 8} in
  let bind (param,_) ty =
    let v = fresh c ty false in
    Option.iter (fun id -> define (current c) id (lazy (Variable v))) param;
    v in
  let params = List.map2 bind fn.params sg.inputs in
  let named = List.filter_map Fun.id (List.map2 (fun ((name,_) as p) ty ->
    Option.map (fun id -> id,bind p ty) name) fn.results sg.outputs) in
  c.locals := List.map snd named;
  let setup = List.map (fun (_,v) -> Statement.set v (Term.zero v.I.ty)) named in
  let body = Statement.statements {c with named} fn.body in
  check_used (current c);
  if sg.outputs <> [] && not (Statement.terminates c fn.body) then
    error fn.name.at "missing return in %s" fn.name.it;
  { I.name=sg.symbol; params; results=sg.outputs; locals=List.rev !(c.locals);
    body=setup @ body }, !(c.deps)

let compile ~executable files =
  let top = (List.hd files).package in
  if executable && top.it <> "main" then error top.at "executable requires package main";
  let package = new_scope () in
  let serial = ref 0 and init_locals = ref [] in
  let constants = ref [] and variables = ref [] and functions = ref [] in
  let scopes = List.map (fun file ->
    if file.package.it <> top.it then error file.package.at "mixed packages in input";
    let imports = new_scope () in
    List.iter (fun (alias,path) ->
      if path.it <> "fmt" then error path.at "unsupported import %S" path.it;
      let id = Option.value alias ~default:path in
      if id.it="init" then error id.at "cannot import package as init";
      define ~check_use:true imports id (lazy Import)) file.imports;
    let c = {serial; scopes=[imports;package]; locals=init_locals; deps=ref [];
             iota=None; results=[]; named=[]; controls=[];
             labels=Hashtbl.create 0; breaks=Hashtbl.create 0;
             panics=Hashtbl.create 8} in
    List.iter (fun ((id,_,_) as a) ->
      if id.it="init" || (id.it="main" && top.it="main") then
        error id.at "invalid package declaration of %s" id.it;
      constants := Expression.alias c package a :: !constants) file.aliases;
    List.iter (register (top.it="main") c package constants variables) file.globals;
    List.iter (fun fn ->
      let name = fn.name in
      if (name.it="init" || (name.it="main" && top.it="main")) &&
         (fn.params<>[] || fn.results<>[]) then
        error name.at "func %s must have no arguments or results" name.it;
      let symbol = match name.it with
        | "main" -> "$main"
        | "init" | "_" -> incr serial; "$" ^ name.it ^ string_of_int !serial
        | n -> n in
      let sg = lazy (
        let types = List.map (fun (_,t) -> Expression.declared_type c t) in
        {symbol; inputs=types fn.params; outputs=types fn.results}) in
      if name.it <> "init" then define package name (lazy (Function (Lazy.force sg)));
      functions := (c,fn,sg) :: !functions) file.funcs;
    imports) files in
  List.iter (Hashtbl.iter (fun name e ->
    if Hashtbl.mem package name then error e.ident.at "%s conflicts with package declaration" name)) scopes;
  if top.it="main" && not (Hashtbl.mem package "main") then error top.at "missing func main";
  List.iter (fun v -> ignore (Lazy.force v)) (List.rev !constants);
  let initializers = List.map Lazy.force (List.rev !variables) in
  let deps = Hashtbl.create 16 in
  let inits = ref [] in
  let funcs = List.map (fun (c,fn,lazy_sg) ->
    let sg = Lazy.force lazy_sg in
    let f,dependencies = compile_function c fn sg in
    Hashtbl.add deps sg.symbol dependencies;
    if fn.name.it="init" then inits := I.Invoke(sg.symbol,[],[]) :: !inits;
    f) (List.rev !functions) in
  List.iter check_used scopes;
  let setup = order initializers deps in
  let globals = List.concat_map (fun a -> a.vars) initializers in
  let funcs = if top.it <> "main" then funcs else
    let body = setup @ List.rev !inits @ [I.Invoke("$main",[],[])] in
    { I.name="main"; params=[]; results=[]; locals=List.rev !init_locals; body } :: funcs in
  {I.globals; funcs}
