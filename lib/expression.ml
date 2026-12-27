open Ast
open Diagnostic
open Scope
module T = Term

type group = Singles of T.t list | Tuple of string * I.expr list * I.typ list
type call =
  | Conversion of T.t
  | DecodeInto of I.expr
  | Apply of signature * I.expr list
  | Effect of I.stmt

let kinds = function Singles xs -> List.map (fun t -> t.T.kind) xs | Tuple (_,_,ts) -> ts
let coerce c at targets values =
  arity at (List.length targets) (List.length (kinds values));
  match values with
  | Singles xs ->
      let assign ty (x:T.t) =
        match ty with
        | I.Handle name when Catalog.is_interface name && x.kind<>ty &&
                             x.kind<>I.UntypedNil && Catalog.implements x.kind name ->
            let source = Foreign.argument at name x in
            T.default at (Foreign.single c at ("T:"^name) [source] ty)
        | I.Handle name when x.kind=ty && Catalog.underlying_name ty="struct" ->
            T.default at (Foreign.single c at ("T:"^name) [T.default at x] ty)
        | _ -> T.assign at ty x in
      I.Values (List.map2 assign targets xs)
  | Tuple (fn,args,tys) ->
      if not (List.for_all2 T.assignable targets tys) then error at "incompatible multi-value assignment";
      I.Multi(fn,args,tys)

(* A multi-result call can occupy the entire argument list. Evaluate it
   exactly once at the point where the first argument would be evaluated. *)
let unpack c at targets values =
  match coerce c at targets values with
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

let pointee c at ty = match I.underlying ty with
  | I.Pointer t -> t
  | I.NamedPtr (id,_) -> Lazy.force (Hashtbl.find c.pointees id)
  | _ -> error at "cannot dereference %s" (T.name ty)

(* fmt and panic can dispatch to methods through interfaces. Reject that
   implicit call until its evaluation and recovery rules are implemented. *)
let check_format c at ty =
  let methods ty =
    let custom name = match find_method c at ty name with
      | Some {inputs=[_];outputs=[I.String];_} -> true
      | _ -> false in
    if custom "Error" || custom "String" then
      error at "implicit Error or String method calls are not supported" in
  let rec inspect top ty =
    methods ty;
    match I.underlying ty with
    | I.Struct fields -> List.iter (fun (_,t) -> inspect false t) fields
    | I.Array (_,t) | I.SliceTy t -> inspect false t
    | I.Pointer _ | I.NamedPtr _ ->
        let elem = pointee c at ty in
        (match ty with I.NamedPtr _ -> methods elem | _ -> ());
        (* fmt only follows the first pointer to a struct. Stop at nested
           pointers so recursive type graphs cannot cause infinite walks. *)
        (match I.underlying elem with
         | I.Struct _ as t when top -> inspect false t
         | _ -> ())
    | _ -> () in
  inspect true ty

let check_pointee at ty =
  if not (I.cell_type ty) || Foreign.library_type ty then
    error at "unsupported native pointer target %s" (T.name ty);
  ty

let pointer_type c at ty =
  let t = check_pointee at ty in
  (match t with
   | I.Defined (id,_,_) -> Hashtbl.replace c.pointees id (lazy t)
   | _ -> ());
  I.pointer t

let deref c at (x:I.expr) =
  {I.ty=pointee c at x.ty; op=I.Deref x}

let rec expression c e =
  let at = e.at in
  match e.it with
  | Int n -> T.constant at I.Int true (I.Number n)
  | Float s -> T.float_literal at s
  | Rune n -> T.raw I.Int32 (I.Number (Z.of_int n))
  | String s -> T.raw I.String (I.Bytes s)
  | Name name -> lookup c at name
  | FuncLit _ -> error at "function literal requires a direct call, short declaration or supported callback"
  | ElidedLit _ -> error at "missing composite literal type"
  | StructLit (typ,items) -> record_literal c at (declared_type c typ) items
  | MapLit (typ,items) ->
      let ty = declared_type c typ in
      let key,elem = match Catalog.collection ty with
        | Some (Catalog.Map (key,elem)) -> key,elem
        | _ -> error at "expected a map type" in
      let seen = Hashtbl.create 8 in
      let entry = function
        | None,e -> error e.at "map literal requires keys"
        | Some k,v ->
            let k' = Foreign.argument k.at key (expression c k) in
            (match k'.op with
             | I.Const value ->
                 if Hashtbl.mem seen value then error k.at "duplicate constant map key";
                 Hashtbl.add seen value ()
             | _ -> ());
            [k'; Foreign.argument v.at elem (expression c v)] in
      let count = T.plain I.Int (I.Number (Z.of_int (List.length items))) in
      Foreign.single c at ("B:"^Catalog.typename ty) (count::List.concat_map entry items) ty
  | TypeExpr _ -> error at "a type is not a value"
  | Spread _ -> error at "invalid use of ... outside variadic argument"
  | SliceLit (typ,items) ->
      let elem = declared_type c typ in
      if elem=I.String || T.floating elem || Foreign.library_type elem then (
        let name = "[]"^Catalog.typename elem in
        let values = List.map (function
          | None,e -> Foreign.argument e.at (Catalog.typename elem) (expression c e)
          | Some e,_ -> error e.at "unsupported keyed slice literal") items in
        Foreign.single c at ("S:"^name) values (I.Handle name))
      else literal ~slice:true c at None elem items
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
  | Unary ("&",x) ->
      (match (strip x).it with
       | StructLit (Qualified _ as typ,items) ->
           let ty = declared_type c typ in
           let v = T.default at (record_literal c at ty items) in
           Foreign.single c at "N:copy" [v] (I.Handle ("*"^Catalog.typename ty))
       | _ ->
           let value = T.default x.at (expression c x) in
           let ty = pointer_type c at value.ty in
           let op = match (strip x).it with
             | NamedLit _ | StructLit _ -> I.Allocate value
             | _ when I.addressable value -> I.Address value
             | _ -> error x.at "cannot take the address of this expression" in
           T.runtime {I.ty; op})
  | Unary ("*",x) -> T.runtime (deref c at (T.default x.at (expression c x)))
  | Unary (op,x) -> T.unary at op (expression c x)
  | Binary (op,a,b) ->
      let a = expression c a in
      let b = expression c b in
      (match a.kind,b.kind with
       | I.Handle x,I.Handle y when (op="==" || op="!=") && x=y &&
           (Catalog.is_interface x || String.starts_with ~prefix:"*" x) ->
           Foreign.single c at ("E:"^op) [T.default at a;T.default at b] I.Bool
       | _ -> T.binary at op a b)
  | Index (s,i) ->
      let src = expression c s and index = expression c i in
      (match Catalog.collection src.kind with
       | Some collection ->
           let key,idx,elem = Foreign.index i.at collection index in
           Foreign.single c at key [T.default at src;idx] (Catalog.resolve at elem)
       | _ -> T.index at src index)
  | Slice (s,lo,hi) -> T.slice at (expression c s)
      (Option.map (expression c) lo) (Option.map (expression c) hi) None
  | FullSlice (s,lo,hi,m) -> T.slice at (expression c s)
      (Option.map (expression c) lo) (Some (expression c hi)) (Some (expression c m))
  | Selector (base,id) ->
      (match Foreign.selector c base with
       | Some p ->
           (match source_member c p id with
            | Some (Constant t) -> t
            | Some (Variable v) -> T.runtime (load v)
            | Some _ -> error id.at "%s is not a scalar value" id.it
            | None -> Foreign.member c id.at (p ^ "." ^ id.it))
       | None ->
           let x = T.default at (expression c base) in
           if Foreign.library_type x.ty then Foreign.field c id.at x id.it else
           let x = if I.is_pointer x.ty then deref c at x else x in
           let i,ty = field id x.ty in
           T.runtime {I.ty;op=I.Field(x,i)})
  | Call (f,args) -> single at (call c f args)

and dimension c e =
  match (expression c e).form with
  | T.Known (I.Number n) when Z.sign n >= 0 ->
      if Z.gt n (Z.of_int 4096) then error e.at "array exceeds limit of 4096 elements";
      Z.to_int n
  | _ -> error e.at "array length or key must be a nonnegative integer constant"

and declared_type c = function
  | Pointer (at,(Named id as elem)) ->
      (* The declaration exists before its fields are forced. Only a pointer
         may break a recursive type dependency, never a by-value field. *)
      (match find c id.it with
       | Some {nominal=Some key; binding; _} ->
           if not (Hashtbl.mem c.pointees key) then
             Hashtbl.add c.pointees key (lazy (
               match Lazy.force binding with
               | Alias t -> check_pointee at t
               | _ -> assert false));
           I.NamedPtr (key,id.it)
       | _ -> pointer_type c at (declared_type c elem))
  | Pointer (at,elem) -> pointer_type c at (declared_type c elem)
  | Named id -> named_type c id
  | Qualified (id,member) ->
      let path = Foreign.import c id in
      (match source_member c path member with
       | Some (Alias t) -> t
       | Some _ -> error member.at "%s is not a type" member.it
       | None -> Catalog.source_type member.at (path ^ "." ^ member.it))
  | Map (at,key,value) ->
      let key = declared_type c key and value = declared_type c value in
      let basic t = Catalog.builtin (Catalog.typename t) = Some t in
      if not (basic key && (I.integer key || key=I.String || key=I.Bool)) then
        error at "unsupported map key type %s" (T.name key);
      if not (basic value || Foreign.library_type value ||
              match value with I.SliceTy t -> basic t | _ -> false) then
        error at "unsupported map value type %s" (T.name value);
      I.Handle ("map["^Catalog.typename key^"]"^Catalog.typename value)
  | Struct (_,groups) ->
      let used = Hashtbl.create 8 in
      let fields = List.concat_map (fun (names,typ) ->
        let ty = declared_type c typ in
        List.map (fun id ->
          if not (I.cell_type ty) then
            error id.at "unsupported field type %s" (T.name ty);
          if id.it<>"_" && Hashtbl.mem used id.it then error id.at "duplicate field %s" id.it;
          Hashtbl.replace used id.it ();
          id.it,ty) names) groups in
      I.Struct fields
  | SliceType elem ->
      let t = declared_type c elem in
      if t=I.String || T.floating t || Foreign.library_type t then I.Handle ("[]"^Catalog.typename t) else (
      if not (I.integer t || I.underlying t=I.Bool) then (
        let rec location = function
          | Named id | Qualified (id,_) -> id.at | Array (size,_) -> size.at | SliceType t -> location t
          | Pointer(at,_) | Struct(at,_) | Map(at,_,_) -> at in
        error (location elem) "unsupported slice element type");
      I.SliceTy t)
  | Array (size,elem) ->
      let ty = declared_type c elem in
      if not (T.array_element ty) then error size.at "unsupported array element type";
      I.Array(dimension c size,ty)

and record_literal c at ty items =
  match ty with
  | I.Handle name when Catalog.underlying_name ty="struct" ->
      let seen = Hashtbl.create 8 in
      let item = function
        | None,e -> error e.at "library struct literals require field names"
        | Some key,e ->
            let id = identifier key in
            let field = name,id.it in
            let catalog = Catalog.get () in
            (match Hashtbl.find_opt catalog.fields field with
             | Some ft when Hashtbl.mem catalog.offsets field ->
                 if Hashtbl.mem seen id.it then error id.at "duplicate field %s" id.it;
                 Hashtbl.add seen id.it ();
                 [T.plain I.String (I.Bytes id.it);Foreign.argument e.at ft (expression c e)]
             | _ -> error id.at "unknown or inaccessible field %s" id.it) in
      Foreign.single c at ("G:"^name) (List.concat_map item items) ty
  | _ ->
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
  if not (if slice then T.scalar_element elem else T.array_element elem) then
    error at "unsupported array element type";
  let next = ref 0 and maximum = ref 0 and used = Hashtbl.create 8 in
  let item (key,value) =
    let pos = match key with None -> !next | Some e -> dimension c e in
    if pos >= Option.value size ~default:4096 then error value.at "array literal index out of bounds";
    if Hashtbl.mem used pos then error value.at "duplicate array index %d" pos;
    Hashtbl.add used pos ();
    next := pos+1;
    maximum := max !maximum !next;
    let init = match value.it with
      | ElidedLit items -> record_literal c value.at elem items
      | _ -> expression c value in
    pos,T.assign value.at elem init in
  let elements = List.map item items in
  let ty = if slice then I.SliceTy elem else I.Array(Option.value size ~default:!maximum,elem) in
  T.runtime {I.ty; op=I.Literal elements}

and single at = function
  | Conversion t -> t
  | DecodeInto x -> T.runtime x
  | Apply ({symbol;outputs=[ty];_},args) -> T.runtime {I.ty; op=I.Call(symbol,args)}
  | _ -> error at "call does not produce a single supported value"

and group ?(count=1) c = function
  | [{it=Index (s,i);at}] when count=2 ->
      let src = expression c s and index = expression c i in
      (match Catalog.collection src.kind with
       | Some (Catalog.Map (key,elem)) ->
           let args = [T.default at src; Foreign.argument i.at key index] in
           let sg,args = Foreign.bridge c at "J:ok" args [Catalog.resolve at elem;I.Bool] in
           Tuple(sg.symbol,args,sg.outputs)
       | _ -> error at "only a map index can return a second value")
  | [e] when (match (strip e).it with Call _ -> true | _ -> false) ->
      (match (strip e).it with
       | Call (f,args) ->
          (match call c f args with
           | Apply ({symbol;outputs=(_::_::_ as tys);_},xs) -> Tuple(symbol,xs,tys)
           | q -> Singles [single e.at q])
       | _ -> assert false)
  | es -> Singles (List.map (expression c) es)

and allocation_type c e =
  match (strip e).it with
  | Name name -> named_type c {it=name;at=e.at}
  | TypeExpr t -> declared_type c t
  | Unary ("*",x) -> pointer_type c e.at (allocation_type c x)
  | _ -> error e.at "new expects a type"

and make_slice c at args =
  let typ,sizes = match args with
    | typ::sizes -> typ,sizes
    | [] -> error at "make requires a type" in
  let ty = match (strip typ).it with
    | TypeExpr t -> declared_type c t
    | Name name -> named_type c {it=name;at=typ.at}
    | Selector (base,id) ->
        (match Foreign.selector c base with
         | Some path -> Catalog.source_type id.at (path^"."^id.it)
         | None -> error typ.at "expected a type")
    | _ -> error typ.at "expected slice or map type" in
  let number e = T.bound e.at (expression c e) in
  let as_int x = T.default at (T.convert at I.Int (T.runtime x)) in
  match Catalog.collection ty,sizes with
  | Some (Catalog.Map _),([]|[_]) ->
      let n = match sizes with [] -> T.zero I.Int | e::_ -> as_int (number e) in
      Foreign.single c at ("B:"^Catalog.typename ty) [n] ty
  | _ ->
  let len,cap = match sizes with
    | [len] -> len,None
    | [len;cap] -> len,Some cap
    | _ -> error at "make requires slice type, length and optional capacity" in
  let n = number len and m = Option.map number cap in
  T.ordered at (Some n) m;
  (match Catalog.collection ty with
   | Some (Catalog.Slice _) ->
       Foreign.single c at ("K:"^Catalog.typename ty) (List.map as_int (n::Option.to_list m)) ty
   | _ -> ignore (T.element_type at ty); T.runtime {I.ty;op=I.Make(n,m)})

and append c at args =
  match args with
  | [first;{it=Spread tail;_}] ->
      let x = T.default at (expression c first) in
      (match Catalog.collection x.ty with
       | Some (Catalog.Slice _) ->
           let y = T.assign at x.ty (expression c tail) in
           Foreign.single c at "&:" [x;y] x.ty
       | _ ->
      let elem = T.element_type at x.ty in
      let tail = expression c tail in
      let y = if elem=I.Uint8 && I.underlying tail.kind=I.String
        then T.default at tail else T.assign at (I.SliceTy elem) tail in
      T.runtime {I.ty=x.ty;op=I.AppendSlice(x,y)})
  | _ ->
      let values = group c args in
      match kinds values with
      | [] -> error at "append requires a slice"
      | ty::rest ->
          (match Catalog.collection ty,values with
           | Some (Catalog.Slice elem),Singles (first::more) ->
               let xs = T.default at first::List.map (Foreign.argument at elem) more in
               Foreign.single c at "+:" xs ty
           | _ ->
          let elem = T.element_type at ty in
          let args = unpack c at (ty::List.map (fun _ -> elem) rest) values in
          T.runtime {I.ty;op=I.Append(List.hd args,List.tl args)})

and copy_slices c at args =
  let g = group c args in
  match unpack c at (kinds g) g with
  | [a;b] ->
      let elem = T.element_type at a.ty in
      if not (elem=I.Uint8 && I.underlying b.ty=I.String) && elem <> T.element_type at b.ty then
        error at "copy requires identical slice element types";
      T.runtime {I.ty=I.Int;op=I.Copy(a,b)}
  | _ -> error at "copy requires two arguments"

and call ?(statement=false) c fn args =
  let at = fn.at in
  let one () =
    match args with [x] -> expression c x | _ -> error at "expected one argument" in
  let no_arg_function (x:I.expr) =
    match x.ty with
    | I.Handle n when String.starts_with ~prefix:"func()(" n && String.ends_with ~suffix:")" n ->
        arity at 0 (List.length args);
        let results = String.sub n 7 (String.length n-8) in
        let outs = if results="" then [] else List.map (Catalog.resolve at) (String.split_on_char ',' results) in
        let sg,actuals = Foreign.bridge c at "F+" [x] outs in Apply(sg,actuals)
    | _ -> error at "expected a supported function value" in
  let terms = function
    | Singles ts -> ts
    | Tuple _ as g -> List.map T.runtime (unpack c at (kinds g) g) in
  let foreign ?(spread=false) key g =
    let sg,xs = Foreign.apply ~spread c at key (Callback.interfaces c at key (terms g)) in Apply(sg,xs) in
  let library_args key args =
    match args with
    | [e] when (match (strip e).it with Call _ -> true | _ -> false) -> group c args
    | _ -> Singles (List.map (fun e ->
        match (strip e).it with
        | FuncLit fn -> Callback.named c e.at key (c.literal c fn)
        | Name name ->
            (match resolve c e.at name with
             | Some (Function f) -> Callback.named c e.at key f
             | _ -> expression c e)
        | _ -> expression c e) args) in
  let print p =
    let g = group c args in
    if p=I.FmtPrint || p=I.FmtPrintln then List.iter (check_format c at) (kinds g);
    if (p=I.Print || p=I.Println) &&
       List.exists (fun t -> match I.underlying t with
         | I.Array _ | I.SliceTy _ | I.Struct _ | I.Handle _ | I.Float32 | I.Float64 -> true
         | _ -> false) (kinds g)
    then error at "unsupported builtin print argument";
    if (p=I.FmtPrint || p=I.FmtPrintln) &&
       (not statement || List.exists (fun t -> t<>I.UntypedNil && Foreign.needs_library t) (kinds g))
    then foreign (if p=I.FmtPrint then "fmt.Print" else "fmt.Println") g
    else
      (* An untyped nil passed to fmt has no dynamic type. A null scalar
         pointer has the same formatting and spacing in the native printer. *)
      let types = List.map (function
        | I.UntypedNil when p=I.FmtPrint || p=I.FmtPrintln -> I.Pointer I.Int
        | ty -> ty) (kinds g) in
      Effect (I.Output(p,unpack c at types g)) in
  match (strip fn).it with
  | FuncLit fn ->
      let sg = c.literal c fn in
      Apply(sg,unpack c at sg.inputs (group c args))
  | Index ({it=Selector (base,id);_},arg) when id.it="TypeFor" && Foreign.selector c base=Some "reflect" ->
      let ty = match (strip arg).it with
        | Name n -> named_type c {it=n;at=arg.at}
        | _ -> error arg.at "expected a type argument" in
      foreign ("reflect.TypeFor#" ^ Catalog.typename ty) (group c args)
  | Call _ -> no_arg_function (T.default at (expression c fn))
  | TypeExpr t -> Conversion (T.convert at (declared_type c t) (one ()))
  | Name name ->
      (match resolve c at name with
       | Some (Function f) -> Apply(f,unpack c at f.inputs (group c args))
       | Some (Variable v) -> no_arg_function (load v)
       | Some (Alias ty) -> Conversion (T.convert at ty (one ()))
       | Some _ -> error at "%s is not callable" name
       | None ->
           match name with
           | "make" -> Conversion (make_slice c at args)
           | "new" ->
               (match args with
                | [{it=Selector (base,id);_}] ->
                    (match Foreign.selector c base with
                     | Some path ->
                         let name = path^"."^id.it in
                         ignore (Catalog.source_type id.at name);
                         Conversion (Foreign.single c at ("N:"^name) [] (I.Handle ("*"^name)))
                     | None -> error id.at "expected a library type")
                | [e] ->
                    let t = allocation_type c e in
                    let ty = pointer_type c at t in
                    Conversion (T.runtime {I.ty;op=I.Allocate (T.zero t)})
                | _ -> error at "new expects one type")
           | "append" -> Conversion (append c at args)
           | "copy" -> Conversion (copy_slices c at args)
           | "clear" ->
               let x = T.default at (one ()) in
               if Catalog.collection x.ty<>None then Effect (Foreign.effect_call c at "C:" [x])
               else (ignore (T.element_type at x.ty); Effect (I.Clear x))
           | "delete" ->
               (match args with
                | [m;k] ->
                    let x = T.default at (expression c m) in
                    (match Catalog.collection x.ty with
                     | Some (Catalog.Map (key,_)) ->
                         Effect (Foreign.effect_call c at "Y:" [x;Foreign.argument k.at key (expression c k)])
                     | _ -> error m.at "delete requires a map")
                | _ -> error at "delete requires two arguments")
           | "len" ->
               let x = one () in
               (match Catalog.collection x.kind with
                | Some _ ->
                    Conversion (Foreign.single c at "L:" [T.default at x] I.Int)
                | _ -> Conversion (T.length at x))
           | "cap" ->
               let x = one () in
               (match I.underlying x.kind with
                | I.Array _ -> Conversion (T.length at x)
                | I.SliceTy _ -> Conversion (T.runtime {I.ty=I.Int;op=I.Cap (T.default at x)})
                | I.Handle _ when (match Catalog.collection x.kind with Some (Catalog.Slice _) -> true | _ -> false) ->
                    Conversion (Foreign.single c at "U:" [T.default at x] I.Int)
                | _ -> error at "cap requires an array or slice")
           | "min" | "max" ->
               let xs = match group c args with
                 | Singles ts -> ts
                 | Tuple _ as g -> List.map T.runtime (unpack c at (kinds g) g) in
               (match xs with
                | [] -> error at "%s requires an argument" name
                | x::rest ->
                    if not (T.numeric x.kind || I.underlying x.kind=I.String) then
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
               if x.ty=I.Handle "error" then Effect (Foreign.effect_call c at "X:" [x]) else (
               (match I.underlying x.ty with
                | I.Array _ | I.SliceTy _ | I.Struct _ | I.Handle _ | I.Float32 | I.Float64 ->
                    error at "unsupported panic argument"
                | I.Pointer _ | I.NamedPtr _ -> error at "unsupported pointer panic argument"
                | _ -> ());
               let name = match x.ty with
                 | I.Defined(_,name,_) -> Some ("main." ^ name)
                 | _ -> None in
               Effect (I.Panic(name,x)))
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
       | Some (Import path) when (match base.it with Name _ -> true | _ -> false) ->
           (match source_member c path member with
            | Some (Function sg) -> Apply(sg,unpack c at sg.inputs (group c args))
            | Some (Alias ty) -> Conversion (T.convert at ty (one ()))
            | Some _ -> error member.at "%s is not callable" member.it
            | None ->
           let key = path^"."^member.it in
           (match List.rev args with
            | {it=Spread tail;_}::rest ->
                foreign ~spread:true key (library_args key (List.rev (tail::rest)))
            | {it=Unary ("&",dst);_}::rest when
                List.mem key ["encoding/json.Unmarshal";"encoding/xml.Unmarshal";"encoding/binary.Read"] &&
                (match (strip dst).it with Name _ -> true | _ -> false) ->
                let v = Option.get (target ~read:true c dst) in
                DecodeInto (Foreign.decode c at key (List.map (expression c) (List.rev rest)) v)
            | _ -> match key with
            | "unsafe.Sizeof" | "unsafe.Alignof" ->
                let source = T.default at (one ()) in
                let bytes,alignment = Layout.size_align at source.ty in
                let n = if key="unsafe.Sizeof" then bytes else alignment in
                Conversion (T.constant at I.Uintptr false (I.Number (Z.of_int n)))
            | "unsafe.Offsetof" ->
                (match args with
                 | [e] ->
                     (match (strip e).it with
                      | Selector (x,field) ->
                          let base = expression c x in
                          let n = Layout.offset at base.kind field.it in
                          Conversion (T.constant at I.Uintptr false (I.Number (Z.of_int n)))
                      | _ -> error at "unsafe.Offsetof requires a selector")
                 | _ -> error at "unsafe.Offsetof requires one argument")
            | "fmt.Print" -> print I.FmtPrint
            | "fmt.Println" -> print I.FmtPrintln
            | _ when Hashtbl.mem (Catalog.get ()).types key ->
                Conversion (T.convert at (Catalog.source_type at key) (one ()))
            | _ -> foreign key (library_args key args)))
       | Some (Alias ty) -> method_call ty None
       | _ ->
           let x = T.default base.at (expression c base) in
           if Foreign.library_type x.ty then (
             let addressable = match x.op with I.Load _ -> true | _ -> false in
             let sg,actuals = Foreign.method_call c member.at x addressable member.it (terms (group c args)) in
             Apply(sg,actuals))
           else
             let receiver = match x.ty with
               | I.NamedPtr _ -> deref c base.at x
               | _ -> x in
             method_call receiver.ty (Some receiver))
  | _ -> error at "unsupported call target"

let alias c scope (id,is_alias,t) =
  incr c.serial;
  let key = !(c.serial) in
  let binding = lazy (
    let ty = declared_type c t in
    Alias (if is_alias then ty else I.Defined(key,id.it,I.underlying ty))) in
  let nominal = if is_alias then None else Some key in
  define ?nominal scope id binding;
  binding

let invoke c e =
  match (strip e).it with
  | Call (f,args) ->
      (match call ~statement:true c f args with
       | Apply (sg,args) -> I.Invoke(sg.symbol,args,sg.outputs)
       | DecodeInto x -> I.Set([None],I.Values [x])
       | Effect stmt ->
           (match stmt,(strip f).it with
            | I.Panic _,_ | I.Invoke _,Name "panic" -> Hashtbl.replace c.panics e.at ()
            | _ -> ());
           stmt
       | Conversion {form=T.Runtime ({op=I.Copy _;_} as x);_} -> I.Set([None],I.Values [x])
       | Conversion _ -> error e.at "expression value is unused")
  | _ -> error e.at "expected a function call"

let init_values c b =
  let at = (List.hd b.names).at in
  let ty = Option.map (declared_type c) b.annotation in
  let n = List.length b.names in
  let values = match b.values,ty with
    | [],Some t -> Singles (List.init n (fun _ -> T.runtime (Foreign.zero c at t)))
    | [],None -> error at "missing type or initializer"
    | es,_ -> group ~count:n {c with iota=b.iota} es in
  let types = match ty with
    | None -> kinds values
    | Some t -> List.init n (fun _ -> t) in
  arity at n (List.length types);
  types, coerce c at types values

let const_value c (b:Ast.binding) e =
  let t = expression {c with iota=b.iota} e in
  if not (T.is_constant t) then error e.at "initializer is not constant";
  match b.annotation with
  | None -> t
  | Some id ->
      let ty = declared_type c id in
      ignore (T.assign e.at ty t);
      {t with kind=ty; untyped=false}
