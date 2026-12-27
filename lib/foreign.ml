(* Match library calls at source types, before erasure, and create a typed
   wrapper for each distinct ABI signature. No Go compiler is invoked here. *)
open Diagnostic
open Scope
module C = Catalog
module T = Term

let import c (id:Ast.ident) =
  match resolve c id.at id.it with
  | Some (Import p) -> p
  | _ -> error id.at "%s is not an imported package" id.it

let selector c (base:Ast.expr) =
  match base.it with
  | Ast.Name n ->
      (match resolve c base.at n with
       | Some (Import p) -> Some p
       | _ -> None)
  | _ -> None

let bridge c at key args outputs =
  let inputs = List.map (fun (a:I.expr) -> a.ty) args in
  List.iter (fun t -> match I.underlying t with
    | I.Array (_,elem) when not (T.scalar_element elem) ->
        error at "passing struct arrays through the standard library ABI is unsupported"
    | I.Struct _ -> error at "passing local structs through the standard library ABI is unsupported"
    | I.Pointer _ | I.NamedPtr _ -> error at "native pointers cannot cross the SDK boundary"
    | I.UntypedNil -> error at "untyped nil at library boundary"
    | _ -> ()) (inputs @ outputs);
  let key = String.concat "\t" (key :: List.map C.typename inputs) in
  let symbol =
    match List.find_opt (fun f ->
      f.I.body=[I.Bridge key] && f.results=outputs &&
      List.map (fun (v:I.var) -> v.ty) f.params=inputs) !(c.bridges) with
    | Some f -> f.name
    | None ->
        incr c.serial;
        let name = "$std" ^ string_of_int !(c.serial) in
        let params = List.map (fun t -> fresh c t false) inputs in
        c.bridges := {I.name; params;results=outputs;locals=[];body=[I.Bridge key]} :: !(c.bridges);
        name in
  {symbol;inputs;outputs},args

let single c at key args ty =
  let sg,args = bridge c at key args [ty] in
  T.runtime {I.ty;op=I.Call(sg.symbol,args)}

let zero c at t =
  match I.underlying t with
  | I.Handle name when not (C.nilable name) ->
      T.default at (single c at ("Z:"^name) [] t)
  | _ -> T.zero t

let library_type t = match t with
  | I.Defined (id,_,_) -> id<0
  | I.Handle _ -> true
  | _ -> false

let rec needs_library ty =
  library_type ty || T.floating ty || ty=I.UntypedNil ||
  match ty with I.Array (_,t) | I.SliceTy t -> needs_library t | _ -> false

let decode_bytes at s =
  let byte i = match int_of_string_opt ("0x" ^ String.sub s (i*2) 2) with
    | Some n -> Char.chr n
    | None -> error at "invalid standard library string encoding" in
  String.init (String.length s / 2) byte

let constant at name value =
  let ty,untyped = match name with
    | "untyped int" -> I.Int,true
    | "untyped rune" -> I.Int32,true
    | "untyped bool" -> I.Bool,true
    | "untyped float" -> I.Float64,true
    | "untyped string" -> I.String,true
    | _ -> C.resolve at name,false in
  try match I.underlying ty with
    | I.String -> T.constant at ty untyped (I.Bytes (decode_bytes at value))
    | I.Bool -> T.constant at ty untyped (I.Boolean (bool_of_string value))
    | I.Float32 | I.Float64 -> T.rational at ty untyped (Q.of_string value)
    | t when I.integer t -> T.constant at ty untyped (I.Number (Z.of_string value))
    | _ -> error at "unsupported standard library constant type %s" name
  with Invalid_argument _ | Failure _ -> error at "invalid standard library constant of type %s" name

let function_type inputs outputs =
  "func(" ^ String.concat "," inputs ^ ")(" ^ String.concat "," outputs ^ ")"

let member c at key =
  let t = C.get () in
  match Hashtbl.find_opt t.constants key,Hashtbl.find_opt t.variables key with
  | Some (ty,value),_ -> constant at ty value
  | None,Some ty -> single c at ("V:"^key) [] (C.resolve at ty)
  | _ ->
      (match Hashtbl.find_opt t.functions key with
       | Some {variadic=false;params;results} ->
           single c at ("R:"^key) [] (I.Handle (function_type params results))
       | _ -> error at "undefined or unsupported package value %s" key)

let field c at (x:I.expr) name =
  let ty = C.typename x.ty in
  let owner = if String.starts_with ~prefix:"*" ty then String.sub ty 1 (String.length ty-1) else ty in
  match Hashtbl.find_opt (C.get ()).fields (owner,name) with
  | Some ty -> single c at ("D:"^name) [x] (C.resolve at ty)
  | None -> error at "unknown field %s on %s" name ty

let argument at target value =
  let ty = C.resolve at target in
  if value.T.kind=I.UntypedNil then T.assign at ty value
  else if C.is_interface target && C.implements value.kind target then (
    (match value.kind with
     | I.Defined (id,_,_) when id>0 ->
         error at "boxing local defined types in library interfaces is unsupported"
     | _ -> ());
    T.default at value)
  else T.assign at ty value

let arguments at (sg:C.prototype) args =
  let n = List.length args in
  if not sg.variadic then (
    arity at (List.length sg.params) n;
    List.map2 (argument at) sg.params args)
  else
    let rest = List.rev sg.params in
    let last = List.hd rest in
    let fixed = List.rev (List.tl rest) in
    if n < List.length fixed then error at "not enough arguments for variadic function";
    let element = String.sub last 2 (String.length last-2) in
    let targets = fixed @ List.init (n-List.length fixed) (fun _ -> element) in
    List.map2 (argument at) targets args

let apply ?(spread=false) c at key args =
  let functions = (C.get ()).functions in
  let key,prototype =
    match Hashtbl.find_opt functions key,args with
    | None,first::rest ->
        let ty =
          if String.starts_with ~prefix:"cmp." key && first.T.untyped then
            match List.find_opt (fun x -> not x.T.untyped) rest with
            | Some typed -> typed.kind
            | None when List.exists (fun x -> T.floating x.T.kind) args -> I.Float64
            | None when List.exists (fun x -> x.T.kind=I.Int32) args -> I.Int32
            | None -> first.kind
          else first.kind in
        let instance = key ^ "#" ^ C.underlying_name ty in
        instance,Hashtbl.find_opt functions instance
    | prototype,_ -> key,prototype in
  match prototype with
  | None -> error at "undefined or unsupported standard library function %s" key
  | Some sg ->
      let actuals = if spread then (
          if not sg.variadic then error at "cannot use ... with a non-variadic function";
          arguments at {sg with variadic=false} args)
        else match args with
        | _::_ when String.starts_with ~prefix:"maps." key ->
            arity at (List.length sg.params) (List.length args);
            List.map2 (fun param x ->
              if param=C.underlying_name x.T.kind then T.default at x
              else argument at param x) sg.params args
        | _ -> arguments at sg args in
      let outputs = match args with
        | first::_ when String.starts_with ~prefix:"maps.Clone#" key -> [first.T.kind]
        | _ -> List.map (C.resolve at) sg.results in
      bridge c at ((if spread then "V+" else "F:")^key) actuals outputs

(* Decoding APIs consume a pointer synchronously. Carry the writeback as a
   second IR result, including partial writes on error, before any caller
   can observe the returned error. No native stack address leaves LLVM. *)
let decode c at key args (dst:I.var) =
  let proto = Hashtbl.find (C.get ()).functions key in
  if proto.results<>["error"] || List.hd (List.rev proto.params)<>"any" then
    error at "unsupported decoder signature %s" key;
  (match dst.ty with
   | I.Defined (id,_,_) when id>0 -> error at "unsupported local defined decoder target"
   | _ -> ());
  let inputs = arguments at proto (args @ [T.runtime (load dst)]) in
  let result = local c (I.Handle "error") in
  let sg,actuals = bridge c at ("P+"^key) inputs [result.ty;dst.ty] in
  {I.ty=result.ty;op=I.Before([result;dst],sg.symbol,actuals,load result)}

let method_call c at (receiver:I.expr) addressable name args =
  let t = C.typename receiver.ty and methods=(C.get ()).methods in
  let sg = match Hashtbl.find_opt methods (t,name) with
    | Some sg -> sg
    | None when t="error" && name="Error" ->
        {C.params=[]; results=["string"]; variadic=false}
    | None ->
        (match Hashtbl.find_opt methods ("*"^t,name) with
         | Some sg when addressable && (match receiver.ty with I.Handle _ -> true | _ -> false) -> sg
         | _ -> error at "type %s has no supported method %s" t name) in
  let actuals = arguments at sg args in
  bridge c at ("M:"^name) (receiver::actuals) (List.map (C.resolve at) sg.results)

let effect_call c at key args =
  let sg,args = bridge c at key args [] in
  I.Invoke(sg.symbol,args,[])

let index at collection index =
  match collection with
  | C.Slice elem ->
      let n = T.bound at index in
      "I:",n,elem
  | C.Map (key,elem) -> "J:",argument at key index,elem
