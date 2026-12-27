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
      (* Imported functions can only depend on packages initialized before
         this one. Literal bodies have already contributed their own deps. *)
      | Calls fn when Hashtbl.mem seen fn || not (Hashtbl.mem functions fn) -> acc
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

let inputs fn = Option.to_list fn.receiver @ fn.params

(* A receiver's identity is the declared type, shared by all its aliases.
   Register signatures across all files before evaluating initializers. *)
let register_method (c,fn,sg) =
  match fn.receiver with
  | None -> ()
  | Some (_,recv) ->
      let name = fn.name in
      match Expression.declared_type c recv with
      | I.Defined (id,_,base) when id>0 ->
          if I.is_pointer base then error name.at "invalid pointer receiver base type";
          if name.it<>"_" then (
            (match base with
             | I.Struct fields when List.mem_assoc name.it fields ->
                 error name.at "field and method have the same name %s" name.it
             | _ -> ());
            let key = id,name.it in
            if Hashtbl.mem c.methods key then error name.at "duplicate method %s" name.it;
            Hashtbl.add c.methods key sg)
      | _ -> error name.at "receiver must be a defined type in this package"

let compile_function c fn sg =
  let c = nested {c with deps=ref []; locals=ref []; results=sg.outputs;
                          labels=Hashtbl.create 8; breaks=Hashtbl.create 8} in
  let bind (param,_) ty =
    let v = fresh c ty false in
    Option.iter (fun id -> define (current c) id (lazy (Variable v))) param;
    v in
  let params = List.map2 bind (inputs fn) sg.inputs in
  let named = List.filter_map Fun.id (List.map2 (fun ((name,_) as p) ty ->
    Option.map (fun id -> id,bind p ty) name) fn.results sg.outputs) in
  c.locals := List.map snd named;
  let setup = List.map (fun ((id:Ast.ident),v) -> Statement.set v (Foreign.zero c id.at v.I.ty)) named in
  let body = Statement.statements {c with named} fn.body in
  check_used (current c);
  if sg.outputs <> [] && not (Statement.terminates c fn.body) then
    error fn.name.at "missing return in %s" fn.name.it;
  { I.name=sg.symbol; params; results=sg.outputs; locals=List.rev !(c.locals);
    body=setup @ body }, !(c.deps)

(* A non-capturing literal is a private ordinary function. Resolve it in
   the lexical scopes at the declaration point. Outer stack slots cannot
   be accessed until closure environments have an ownership model. *)
let literal c fn =
  let types = List.map (fun (_,t) -> Expression.declared_type c t) in
  incr c.serial;
  let sg = {symbol="$literal"^string_of_int !(c.serial);
            inputs=types fn.params; outputs=types fn.results} in
  let f,deps = compile_function {c with outer=c.scopes; iota=None} fn sg in
  c.bridges := f :: !(c.bridges);
  c.deps := deps @ !(c.deps);
  sg

let compile ?(packages=[]) ~executable files =
  let sources = Hashtbl.create 16 in
  let pointees = Hashtbl.create 16 in
  let methods = Hashtbl.create 16 in
  let bridges = ref [] and blank_imports = ref false in
  let serial = ref 0 and initializations = ref [] in
  let compile_package path files =
    let top = (List.hd files).package in
    if path<>"" && top.it="main" then error top.at "cannot import a main package";
    if path="" && executable && top.it <> "main" then error top.at "executable requires package main";
    let package = new_scope () and init_locals = ref [] in
    let constants = ref [] and variables = ref [] and functions = ref [] in
    let scopes = List.map (fun file ->
      if file.package.it <> top.it then error file.package.at "mixed packages in input";
      let imports = new_scope () in
      List.iter (fun (alias,(path:Ast.ident)) ->
        let name = match Hashtbl.find_opt sources path.it with
          | Some (name,_) -> name
          | None -> Catalog.package path.at path.it in
        let id = Option.value alias ~default:{path with it=name} in
        if id.it="init" then error id.at "cannot import package as init";
        if id.it="_" && path.it<>"fmt" && not (Hashtbl.mem sources path.it) then blank_imports := true;
        define ~check_use:true imports id (lazy (Import path.it))) file.imports;
      let c = {serial; pointees; literal; sources; outer=[]; methods; bridges; scopes=[imports;package]; locals=init_locals; deps=ref [];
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
        if fn.receiver=None && (name.it="init" || (name.it="main" && top.it="main")) &&
           (fn.params<>[] || fn.results<>[]) then
          error name.at "func %s must have no arguments or results" name.it;
        let symbol = match fn.receiver,name.it with
          | Some _,_ -> incr serial; "$method" ^ string_of_int !serial
          | None,_ when path<>"" -> incr serial; "$pkg" ^ string_of_int !serial ^ "." ^ name.it
          | None,"main" -> "$main"
          | None,("init" | "_") -> incr serial; "$" ^ name.it ^ string_of_int !serial
          | None,n -> n in
        let sg = lazy (
          let types = List.map (fun (_,t) -> Expression.declared_type c t) in
          {symbol; inputs=types (inputs fn); outputs=types fn.results}) in
        if fn.receiver=None && name.it <> "init" then
          define package name (lazy (Function (Lazy.force sg)));
        functions := (c,fn,sg) :: !functions) file.funcs;
      imports) files in
    List.iter (Hashtbl.iter (fun name e ->
      if Hashtbl.mem package name then error e.ident.at "%s conflicts with package declaration" name)) scopes;
    if top.it="main" && not (Hashtbl.mem package "main") then error top.at "missing func main";
    let functions = List.rev !functions in
    List.iter register_method functions;
    List.iter (fun v -> ignore (Lazy.force v)) (List.rev !constants);
    let initializers = List.map Lazy.force (List.rev !variables) in
    let deps = Hashtbl.create 16 in
    let inits = ref [] in
    let funcs = List.map (fun (c,fn,lazy_sg) ->
      let sg = Lazy.force lazy_sg in
      let f,dependencies = compile_function c fn sg in
      Hashtbl.add deps sg.symbol dependencies;
      if fn.receiver=None && fn.name.it="init" then inits := I.Invoke(sg.symbol,[],[]) :: !inits;
      f) functions in
    List.iter check_used scopes;
    let setup = order initializers deps in
    let globals = List.concat_map (fun a -> a.vars) initializers in
    let init = setup @ List.rev !inits in
    let funcs = if path<>"" then (
      Hashtbl.add sources path (top.it,package);
      incr serial;
      let name = "$pkginit" ^ string_of_int !serial in
      initializations := I.Invoke(name,[],[]) :: !initializations;
      {I.name; params=[]; results=[]; locals=List.rev !init_locals; body=init} :: funcs)
    else if top.it <> "main" then funcs else
      let uses_library = List.exists (fun f -> match f.I.body with [I.Bridge _] -> true | _ -> false) !bridges in
      let imports = if not !blank_imports && not uses_library then [] else (
        bridges := {I.name="$stdinit"; params=[];results=[];locals=[];body=[I.Bridge "P:"]} :: !bridges;
        [I.Invoke("$stdinit",[],[])]) in
      let body = imports @ List.rev !initializations @ init @ [I.Invoke("$main",[],[])] in
      { I.name="main"; params=[]; results=[]; locals=List.rev !init_locals; body } :: funcs in
    {I.globals; funcs; layouts=[]}
  in
  let dependencies = Packages.order files packages
    |> List.map (fun (path,files) -> compile_package path files) in
  let root = compile_package "" files in
  let all = dependencies @ [root] in
  let layouts = Hashtbl.fold (fun id target acc ->
    (id,I.underlying (Lazy.force target))::acc) pointees [] |> List.sort compare in
  {I.layouts; globals=List.concat_map (fun p -> p.I.globals) all;
   funcs=List.rev_append !bridges (List.concat_map (fun p -> p.I.funcs) all)}
