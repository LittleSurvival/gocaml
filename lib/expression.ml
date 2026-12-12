open Ast
open Diagnostic
open Scope
module T = Term

type group = Singles of T.t list | Tuple of string * I.expr list * I.typ list
type call = Conversion of T.t | Apply of signature * I.expr list | Print of I.printer * I.expr list

let kinds = function Singles xs -> List.map (fun t -> t.T.kind) xs | Tuple (_,_,ts) -> ts
let coerce at targets values =
  arity at (List.length targets) (List.length (kinds values));
  match values with
  | Singles xs -> I.Values (List.map2 (T.assign at) targets xs)
  | Tuple (fn,args,tys) ->
      if targets <> tys then error at "incompatible multi-value assignment";
      I.Multi(fn,args,tys)

(* A multi-result call can occupy the entire argument list. Evaluate it
   exactly once at the point where the first argument would be evaluated. *)
let unpack c at targets values =
  match coerce at targets values with
  | I.Values xs -> xs
  | I.Multi(fn,args,tys) ->
      let vars = List.map (local c) tys in
      match vars with
      | [] -> error at "no value used as argument"
      | v::rest -> {I.ty=v.ty; op=I.Before(vars,fn,args,load v)} :: List.map load rest

let lookup c at name =
  match resolve c at name with
  | Some (Constant t) -> t
  | Some (Variable v) -> T.runtime (load v)
  | Some _ -> error at "%s is not a scalar value" name
  | None ->
      match name,c.iota with
      | ("true"|"false"),_ -> T.raw I.Bool (I.Boolean (name="true"))
      | "iota",Some n -> T.num (Z.of_int n)
      | _ -> error at "undefined or unsupported name %s" name

let rec expression c e =
  let at = e.at in
  match e.it with
  | Int n -> T.constant at I.Int true (I.Number n)
  | Rune n -> T.raw I.Int32 (I.Number (Z.of_int n))
  | String s -> T.raw I.String (I.Bytes s)
  | Name name -> lookup c at name
  | Paren e -> expression c e
  | Unary (op,x) -> T.unary at op (expression c x)
  | Binary (op,a,b) ->
      let a = expression c a in
      T.binary at op a (expression c b)
  | Index (s,i) -> T.index at (expression c s) (expression c i)
  | Slice (s,lo,hi) -> T.slice at (expression c s)
      (Option.map (expression c) lo) (Option.map (expression c) hi)
  | Selector _ -> error at "selector only supported for fmt calls"
  | Call (f,args) -> single at (call c f args)

and single at = function
  | Conversion t -> t
  | Apply ({symbol;outputs=[ty];_},args) -> T.runtime {I.ty; op=I.Call(symbol,args)}
  | _ -> error at "call does not produce a single supported value"

and group c = function
  | [e] when (match (strip e).it with Call _ -> true | _ -> false) ->
      (match (strip e).it with
       | Call (f,args) ->
          (match call c f args with
           | Apply ({symbol;outputs=(_::_::_ as tys);_},xs) -> Tuple(symbol,xs,tys)
           | q -> Singles [single e.at q])
       | _ -> assert false)
  | es -> Singles (List.map (expression c) es)

and call c fn args =
  let at = fn.at in
  let one () =
    match args with [x] -> expression c x | _ -> error at "expected one argument" in
  let print p =
    let g = group c args in
    Print(p,unpack c at (kinds g) g) in
  match (strip fn).it with
  | Name name ->
      (match resolve c at name with
       | Some (Function f) -> Apply(f,unpack c at f.inputs (group c args))
       | Some _ -> error at "%s is not callable" name
       | None ->
           match name with
           | "len" -> Conversion (T.length at (one ()))
           | "min" | "max" ->
               let xs = match group c args with
                 | Singles ts -> ts
                 | Tuple _ as g -> List.map T.runtime (unpack c at (kinds g) g) in
               (match xs with
                | [] -> error at "%s requires an argument" name
                | x::rest ->
                    if x.kind = I.Bool then error at "unordered argument to %s" name;
                    let result = List.fold_left (T.binary at name) x rest in
                    (* An earlier extremum can eliminate a constant whose
                       representability must still be checked. *)
                    if not result.untyped then
                      List.iter (fun t -> ignore (T.assign at result.kind t)) xs;
                    Conversion result)
           | "print" -> print I.Print
           | "println" -> print I.Println
           | _ ->
               match List.assoc_opt name T.types with
               | None -> error at "undefined or unsupported function %s" name
               | Some ty -> Conversion (T.convert at ty (one ())))
  | Selector (base,member) ->
      let id = identifier base in
      (match resolve c id.at id.it with
       | Some Import ->
           (match member.it with
            | "Print" -> print I.FmtPrint
            | "Println" -> print I.FmtPrintln
            | _ -> error member.at "unsupported fmt function %s" member.it)
       | _ -> error id.at "%s is not an imported package" id.it)
  | _ -> error at "unsupported call target"

let invoke c e =
  match (strip e).it with
  | Call (f,args) ->
      (match call c f args with
       | Apply (sg,args) -> I.Invoke(sg.symbol,args,sg.outputs)
       | Print (p,args) -> I.Output(p,args)
       | Conversion _ -> error e.at "expression value is unused")
  | _ -> error e.at "expected a function call"

let init_values c b =
  let at = (List.hd b.names).at in
  let ty = Option.map (declared_type c) b.annotation in
  let n = List.length b.names in
  let values = match b.values,ty with
    | [],Some t -> Singles (List.init n (fun _ -> T.runtime (T.zero t)))
    | [],None -> error at "missing type or initializer"
    | es,_ -> group {c with iota=b.iota} es in
  let types = match ty with
    | None -> kinds values
    | Some t -> List.init n (fun _ -> t) in
  arity at n (List.length types);
  types, coerce at types values

let const_value c (b:Ast.binding) e =
  let t = expression {c with iota=b.iota} e in
  if not (T.is_constant t) then error e.at "initializer is not constant";
  match b.annotation with
  | None -> t
  | Some id ->
      let ty = declared_type c id in
      ignore (T.assign e.at ty t);
      {t with kind=ty; untyped=false}
