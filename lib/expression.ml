open Ast
open Diagnostic
open Scope
module T = Term

type group = Singles of T.t list | Tuple of string * I.expr list * I.typ list
type call =
  | Conversion of T.t
  | Apply of signature * I.expr list
  | Effect of I.stmt

let kinds = function Singles xs -> List.map (fun t -> t.T.kind) xs | Tuple (_,_,ts) -> ts
let coerce at targets values =
  arity at (List.length targets) (List.length (kinds values));
  match values with
  | Singles xs -> I.Values (List.map2 (T.assign at) targets xs)
  | Tuple (fn,args,tys) ->
      if not (List.for_all2 T.assignable targets tys) then error at "incompatible multi-value assignment";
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
      | "nil",_ -> T.runtime {I.ty=I.UntypedNil; op=I.Nil}
      | "iota",Some n -> T.num (Z.of_int n)
      | _ -> error at "undefined or unsupported name %s" name

let field id ty =
  if id.it="_" then error id.at "cannot select blank field";
  match I.underlying ty with
  | I.Struct fields ->
      let rec find i = function
        | [] -> error id.at "unknown field %s" id.it
        | (name,t)::rest -> if id.it=name then i,t else find (i+1) rest in
      find 0 fields
  | _ -> error id.at "cannot select field %s from %s" id.it (T.name ty)

let find_method c at ty name =
  match ty with
  | I.Defined (id,_,_) ->
      (match Hashtbl.find_opt c.methods (id,name) with
       | Some sg ->
           (try Some (Lazy.force sg) with Lazy.Undefined ->
              error at "initialization cycle involving method %s" name)
       | None -> None)
  | _ -> None

(* fmt and panic can dispatch to methods through interfaces. Reject that
   implicit call until its evaluation and recovery rules are implemented. *)
let rec check_format c at ty =
  let custom name = match find_method c at ty name with
    | Some {inputs=[_];outputs=[I.String];_} -> true
    | _ -> false in
  if custom "Error" || custom "String" then
    error at "implicit Error or String method calls are not supported";
  match I.underlying ty with
  | I.Struct fields -> List.iter (fun (_,t) -> check_format c at t) fields
  | I.Array (_,t) | I.SliceTy t -> check_format c at t
  | _ -> ()

let rec expression c e =
  let at = e.at in
  match e.it with
  | Int n -> T.constant at I.Int true (I.Number n)
  | Rune n -> T.raw I.Int32 (I.Number (Z.of_int n))
  | String s -> T.raw I.String (I.Bytes s)
  | Name name -> lookup c at name
  | StructLit (typ,items) -> record_literal c at (declared_type c typ) items
  | TypeExpr _ -> error at "a type is not a value"
  | Spread _ -> error at "invalid use of ... outside variadic argument"
  | SliceLit (typ,items) -> literal ~slice:true c at None (declared_type c typ) items
  | ArrayLit (size,elem,items) ->
      let n = Option.map (dimension c) size in
      literal c at n (declared_type c elem) items
  | NamedLit (id,items) ->
      let ty = named_type c id in
      (match I.underlying ty with
       | I.Array(n,t) -> T.convert at ty (literal c at (Some n) t items)
       | I.SliceTy t -> T.convert at ty (literal ~slice:true c at None t items)
       | I.Struct _ -> record_literal c at ty items
       | _ -> error at "invalid composite literal type")
  | Paren e -> expression c e
  | Unary (op,x) -> T.unary at op (expression c x)
  | Binary (op,a,b) ->
      let a = expression c a in
      T.binary at op a (expression c b)
  | Index (s,i) -> T.index at (expression c s) (expression c i)
  | Slice (s,lo,hi) -> T.slice at (expression c s)
      (Option.map (expression c) lo) (Option.map (expression c) hi) None
  | FullSlice (s,lo,hi,m) -> T.slice at (expression c s)
      (Option.map (expression c) lo) (Some (expression c hi)) (Some (expression c m))
  | Selector (base,id) ->
      let x = T.default at (expression c base) in
      let i,ty = field id x.ty in
      T.runtime {I.ty;op=I.Field(x,i)}
  | Call (f,args) -> single at (call c f args)

and dimension c e =
  match (expression c e).form with
  | T.Known (I.Number n) when Z.sign n >= 0 ->
      if Z.gt n (Z.of_int 4096) then error e.at "array exceeds limit of 4096 elements";
      Z.to_int n
  | _ -> error e.at "array length or key must be a nonnegative integer constant"

and declared_type c = function
  | Named id -> named_type c id
  | Struct (_,groups) ->
      let used = Hashtbl.create 8 in
      let fields = List.concat_map (fun (names,typ) ->
        let ty = declared_type c typ in
        List.map (fun id ->
          if not (I.integer ty || List.mem (I.underlying ty) [I.Bool;I.String]) then
            error id.at "unsupported field type %s" (T.name ty);
          if id.it<>"_" && Hashtbl.mem used id.it then error id.at "duplicate field %s" id.it;
          Hashtbl.replace used id.it ();
          id.it,ty) names) groups in
      I.Struct fields
  | SliceType elem ->
      let t = declared_type c elem in
      if not (I.integer t || I.underlying t=I.Bool) then (
        let rec location = function
          | Named id -> id.at | Array (size,_) -> size.at | SliceType t -> location t
          | Struct(at,_) -> at in
        error (location elem) "unsupported slice element type");
      I.SliceTy t
  | Array (size,elem) ->
      let ty = declared_type c elem in
      if not (I.integer ty || I.underlying ty=I.Bool) then error size.at "unsupported array element type";
      I.Array(dimension c size,ty)

and record_literal c at ty items =
  let fields = match I.underlying ty with
    | I.Struct fields -> Array.of_list fields
    | _ -> error at "expected a struct type" in
  let keyed = match items with (Some _,_)::_ -> true | _ -> false in
  if not keyed && items<>[] then arity at (Array.length fields) (List.length items);
  let used = Hashtbl.create 8 in
  let item i (key,value) =
    let pos,t = match key,keyed with
      | Some id,true -> field (identifier id) ty
      | None,false -> i,snd fields.(i)
      | _ -> error value.at "cannot mix keyed and positional fields" in
    if Hashtbl.mem used pos then error value.at "duplicate field initializer";
    Hashtbl.add used pos ();
    pos,T.assign value.at t (expression c value) in
  T.runtime {I.ty;op=I.Literal (List.mapi item items)}

and literal ?(slice=false) c at size elem items =
  if not (I.integer elem || I.underlying elem=I.Bool) then error at "unsupported array element type";
  let next = ref 0 and maximum = ref 0 and used = Hashtbl.create 8 in
  let item (key,value) =
    let pos = match key with None -> !next | Some e -> dimension c e in
    if pos >= Option.value size ~default:4096 then error value.at "array literal index out of bounds";
    if Hashtbl.mem used pos then error value.at "duplicate array index %d" pos;
    Hashtbl.add used pos ();
    next := pos+1;
    maximum := max !maximum !next;
    pos,T.assign value.at elem (expression c value) in
  let elements = List.map item items in
  let ty = if slice then I.SliceTy elem else I.Array(Option.value size ~default:!maximum,elem) in
  T.runtime {I.ty; op=I.Literal elements}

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

and make_slice c at args =
  let typ,len,cap = match args with
    | [typ;len] -> typ,len,None
    | [typ;len;cap] -> typ,len,Some cap
    | _ -> error at "make requires slice type, length and optional capacity" in
  let ty = match (strip typ).it with
    | TypeExpr t -> declared_type c t
    | Name name -> named_type c {it=name;at=typ.at}
    | _ -> error typ.at "expected slice type" in
  ignore (T.element_type at ty);
  let number e = T.bound e.at (expression c e) in
  let n = number len and m = Option.map number cap in
  T.ordered at (Some n) m;
  T.runtime {I.ty;op=I.Make(n,m)}

and append c at args =
  match args with
  | [first;{it=Spread tail;_}] ->
      let x = T.default at (expression c first) in
      let elem = T.element_type at x.ty in
      let tail = expression c tail in
      let y = if elem=I.Uint8 && I.underlying tail.kind=I.String
        then T.default at tail else T.assign at (I.SliceTy elem) tail in
      T.runtime {I.ty=x.ty;op=I.AppendSlice(x,y)}
  | _ ->
      let values = group c args in
      match kinds values with
      | [] -> error at "append requires a slice"
      | ty::rest ->
          let elem = T.element_type at ty in
          let args = unpack c at (ty::List.map (fun _ -> elem) rest) values in
          T.runtime {I.ty;op=I.Append(List.hd args,List.tl args)}

and copy_slices c at args =
  let g = group c args in
  match unpack c at (kinds g) g with
  | [a;b] ->
      let elem = T.element_type at a.ty in
      if not (elem=I.Uint8 && I.underlying b.ty=I.String) && elem <> T.element_type at b.ty then
        error at "copy requires identical slice element types";
      T.runtime {I.ty=I.Int;op=I.Copy(a,b)}
  | _ -> error at "copy requires two arguments"

and call c fn args =
  let at = fn.at in
  let one () =
    match args with [x] -> expression c x | _ -> error at "expected one argument" in
  let print p =
    let g = group c args in
    if p=I.FmtPrint || p=I.FmtPrintln then List.iter (check_format c at) (kinds g);
    if (p=I.Print || p=I.Println) &&
       List.exists (fun t -> match I.underlying t with
         | I.Array _ | I.SliceTy _ | I.Struct _ -> true | _ -> false) (kinds g)
    then error at "builtin print with aggregate argument is unsupported";
    Effect (I.Output(p,unpack c at (kinds g) g)) in
  match (strip fn).it with
  | TypeExpr t -> Conversion (T.convert at (declared_type c t) (one ()))
  | Name name ->
      (match resolve c at name with
       | Some (Function f) -> Apply(f,unpack c at f.inputs (group c args))
       | Some (Alias ty) -> Conversion (T.convert at ty (one ()))
       | Some _ -> error at "%s is not callable" name
       | None ->
           match name with
           | "make" -> Conversion (make_slice c at args)
           | "append" -> Conversion (append c at args)
           | "copy" -> Conversion (copy_slices c at args)
           | "clear" ->
               let x = T.default at (one ()) in
               ignore (T.element_type at x.ty);
               Effect (I.Clear x)
           | "len" -> Conversion (T.length at (one ()))
           | "cap" ->
               let x = one () in
               (match I.underlying x.kind with
                | I.Array _ -> Conversion (T.length at x)
                | I.SliceTy _ -> Conversion (T.runtime {I.ty=I.Int;op=I.Cap (T.default at x)})
                | _ -> error at "cap requires an array or slice")
           | "min" | "max" ->
               let xs = match group c args with
                 | Singles ts -> ts
                 | Tuple _ as g -> List.map T.runtime (unpack c at (kinds g) g) in
               (match xs with
                | [] -> error at "%s requires an argument" name
                | x::rest ->
                    if not (I.integer x.kind || I.underlying x.kind=I.String) then
                      error at "unordered argument to %s" name;
                    let result = List.fold_left (T.binary at name) x rest in
                    (* An earlier extremum can eliminate a constant whose
                       representability must still be checked. *)
                    if not result.untyped then
                      List.iter (fun t -> ignore (T.assign at result.kind t)) xs;
                    let result = match result.form with
                      | T.Deferred _ -> T.runtime (T.default at result)
                      | _ -> result in
                    if rest=[] && not (T.is_constant result) then
                      Conversion (T.runtime {I.ty=result.kind; op=I.Unary(name,T.default at result)})
                    else Conversion result)
           | "print" -> print I.Print
           | "println" -> print I.Println
           | "panic" ->
               let x = T.default at (one ()) in
               check_format c at x.ty;
               (match I.underlying x.ty with
                | I.Array _ | I.SliceTy _ | I.Struct _ -> error at "panic with aggregate argument is unsupported"
                | _ -> ());
               let name = match x.ty with
                 | I.Defined(_,name,_) -> Some ("main." ^ name)
                 | _ -> None in
               Effect (I.Panic(name,x))
           | _ ->
               match List.assoc_opt name T.types with
               | None -> error at "undefined or unsupported function %s" name
               | Some ty -> Conversion (T.convert at ty (one ())))
  | Selector (base,member) ->
      let method_call ty recv =
        match find_method c member.at ty member.it with
        | None -> error member.at "type %s has no method %s" (T.name ty) member.it
        | Some sg ->
            c.deps := Calls sg.symbol :: !(c.deps);
            let values = group c args in
            let actuals = match recv with
              | None -> unpack c at sg.inputs values
              | Some x -> x :: unpack c at (List.tl sg.inputs) values in
            Apply (sg,actuals) in
      let binding = match (strip base).it with
        | Name name -> resolve c base.at name
        | _ -> None in
      (match binding with
       | Some Import when (match base.it with Name _ -> true | _ -> false) ->
           (match member.it with
            | "Print" -> print I.FmtPrint
            | "Println" -> print I.FmtPrintln
            | _ -> error member.at "unsupported fmt function %s" member.it)
       | Some (Alias ty) -> method_call ty None
       | _ ->
           let x = T.default base.at (expression c base) in
           method_call x.ty (Some x))
  | _ -> error at "unsupported call target"

let alias c scope (id,is_alias,t) =
  incr c.serial;
  let key = !(c.serial) in
  let binding = lazy (
    let ty = declared_type c t in
    Alias (if is_alias then ty else I.Defined(key,id.it,I.underlying ty))) in
  define scope id binding;
  binding

let invoke c e =
  match (strip e).it with
  | Call (f,args) ->
      (match call c f args with
       | Apply (sg,args) -> I.Invoke(sg.symbol,args,sg.outputs)
       | Effect stmt ->
           (match stmt with I.Panic _ -> Hashtbl.replace c.panics e.at () | _ -> ());
           stmt
       | Conversion {form=T.Runtime ({op=I.Copy _;_} as x);_} -> I.Set([None],I.Values [x])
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
