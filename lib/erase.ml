(* Go name identity has already been checked at this boundary. Only machine
   representations cross it. Keep variable IDs, argument order, short circuit
   structure and calls unchanged, even for identity conversions. *)
open Ir

let variable (v : var) = { v with ty = representation v.ty }

let rec expression e =
  let ty = representation e.ty in
  let op = match e.op with
    | Const _ as op -> op
    | Load v -> Load (variable v)
    | Literal items -> Literal (List.map (fun (index,x) -> index, expression x) items)
    | Unary (op,x) -> Unary (op,expression x)
    | Binary (op,x,y) -> Binary (op,expression x,expression y)
    | Convert x -> Convert (expression x)
    | Len x -> Len (expression x)
    | Index (x,n) -> Index (expression x,expression n)
    | Slice (x,lo,hi) ->
        Slice (expression x, Option.map expression lo, Option.map expression hi)
    | Decode (x,n) -> Decode (expression x,expression n)
    | DecodeWidth (x,n) -> DecodeWidth (expression x,expression n)
    | Call (name,args) -> Call (name,List.map expression args)
    | Before (temps,name,args,after) ->
        Before (List.map variable temps,name,List.map expression args,expression after)
  in
  match op with
  | Convert value when value.ty = ty -> value
  | _ -> {ty; op}

let values = function
  | Values xs -> Values (List.map expression xs)
  | Multi (name,args,tys) -> Multi (name,List.map expression args,List.map representation tys)

let target = function
  | Slot v -> Slot (variable v)
  | Element (v,index) -> Element (variable v,expression index)

let rec statement = function
  | Assign (targets,rhs) -> Assign (List.map (Option.map target) targets,values rhs)
  | Update (v,index,op,rhs) -> Update (variable v,expression index,op,expression rhs)
  | Set (vars,rhs) -> Set (List.map (Option.map variable) vars,values rhs)
  | Invoke (name,args,tys) -> Invoke (name,List.map expression args,List.map representation tys)
  | Output (printer,args) -> Output (printer,List.map expression args)
  | Panic (name,x) -> Panic (name,expression x)
  | If (test,yes,no) -> If (expression test,List.map statement yes,List.map statement no)
  | Loop (test,body,post) ->
      Loop (Option.map expression test,List.map statement body,List.map statement post)
  | Switch arms ->
      Switch (List.map (fun (test,body,fall) ->
        Option.map expression test,List.map statement body,fall) arms)
  | Break -> Break
  | Continue -> Continue
  | Return rhs -> Return (values rhs)

let func fn =
  { fn with params = List.map variable fn.params;
            results = List.map representation fn.results;
            locals = List.map variable fn.locals;
            body = List.map statement fn.body }

let program p =
  { globals = List.map variable p.globals; funcs = List.map func p.funcs }

