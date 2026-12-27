open Ast
open Diagnostic
module I = Ir

type signature = { symbol : string; inputs : I.typ list; outputs : I.typ list }
type binding = Variable of I.var | Constant of Term.t | Function of signature | Alias of I.typ | Import of string
type entry = {
  binding : binding Lazy.t;
  nominal : int option;
  ident : ident;
  mutable used : bool;
  check_use : bool
}
type scope = (string,entry) Hashtbl.t
type dependency = Global of int | Calls of string
type control = { label : string option; start : loc; loop : bool }
type context = {
  serial : int ref;
  pointees : (int,I.typ Lazy.t) Hashtbl.t;
  literal : context -> Ast.func -> signature;
  outer : scope list;
  sources : (string,string * scope) Hashtbl.t;
  bridges : I.func list ref;
  methods : (int * string, signature Lazy.t) Hashtbl.t;
  scopes : scope list;
  locals : I.var list ref;
  deps : dependency list ref;
  iota : int option;
  results : I.typ list;
  named : (ident * I.var) list;
  controls : control list;
  labels : (string,bool ref) Hashtbl.t;
  breaks : (loc,unit) Hashtbl.t;
  panics : (loc,unit) Hashtbl.t
}

let new_scope () = Hashtbl.create 16
let nested c = {c with scopes=new_scope () :: c.scopes}
let current c = List.hd c.scopes
let find c name = List.find_map (fun s -> Hashtbl.find_opt s name) c.scopes

let define ?nominal ?(check_use=false) scope id binding =
  if id.it <> "_" then (
    if Hashtbl.mem scope id.it then error id.at "%s redeclared in this block" id.it;
    Hashtbl.add scope id.it { binding; nominal; ident=id; used=false; check_use })

let check_used scope =
  let first = Hashtbl.fold (fun _ e a ->
    if not e.check_use || e.used then a else match a with
    | Some prev when prev.ident.at < e.ident.at -> a
    | _ -> Some e) scope None in
  match first with
  | None -> ()
  | Some e -> error e.ident.at "%s declared and not used" e.ident.it

let resolve ?(read=true) c at name =
  match find c name with
  | None -> None
  | Some e ->
      if read then e.used <- true;
      let value = try Lazy.force e.binding with Lazy.Undefined ->
        error at "initialization cycle involving %s" name in
      (match value with
       | Variable {global=false;_} when List.exists (fun scope ->
           match Hashtbl.find_opt scope name with Some outer -> outer==e | None -> false) c.outer ->
           error at "capturing local variable %s in a function literal is unsupported" name
       | Variable {global=true; id; _} -> c.deps := Global id :: !(c.deps)
       | Function f -> c.deps := Calls f.symbol :: !(c.deps)
       | _ -> ());
      Some value

let named_type c id =
  match resolve c id.at id.it with
  | Some (Alias ty) -> ty
  | Some _ -> error id.at "%s is not a type" id.it
  | None ->
      match List.assoc_opt id.it Term.types with
      | Some t -> t
      | None -> error id.at "unknown or unsupported type %s" id.it

let source_member c path id =
  match Hashtbl.find_opt c.sources path with
  | None -> None
  | Some (_,scope) ->
      let first = Uchar.utf_decode_uchar (String.get_utf_8_uchar id.it 0) in
      if Uucp.Gc.general_category first <> `Lu then
        error id.at "cannot refer to unexported name %s.%s" path id.it;
      match resolve {c with scopes=[scope]} id.at id.it with
      | Some value -> Some value
      | None -> error id.at "undefined name %s.%s" path id.it

let fresh c ty global =
  incr c.serial;
  { I.ty; id = !(c.serial); global }
let local c ty =
  let v = fresh c ty false in
  c.locals := v :: !(c.locals); v

let load (v:I.var) : I.expr = {ty=v.ty; op=I.Load v}
let rec strip e = match e.it with Paren x -> strip x | _ -> e
let identifier e = match e.it with
  | Name s -> {it=s; at=e.at}
  | _ -> error e.at "expected identifier"
let target ?(read=false) c e =
  let id = identifier (strip e) in
  if id.it = "_" && not read then None else
  match resolve ~read c id.at id.it with
  | Some (Variable v) -> Some v
  | None -> error id.at "undefined variable %s" id.it
  | _ -> error id.at "cannot assign to %s" id.it

let arity at expected actual =
  if expected <> actual then error at "expected %d values, got %d" expected actual
