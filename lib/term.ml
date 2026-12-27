(* An untyped left operand of a nonconstant shift gets its type from the
   surrounding expression. Keep that decision open until assignment. *)
open Ir
open Diagnostic

type form = Known of value | Rational of Q.t | Runtime of expr | Deferred of (typ -> expr) * typ Lazy.t
type t = { kind : typ; untyped : bool; form : form }

let types = [
  "int",Int; "uint",Uint; "uintptr",Uintptr; "int8",Int8; "uint8",Uint8;
  "int16",Int16; "uint16",Uint16; "int32",Int32; "uint32",Uint32;
  "int64",Int64; "uint64",Uint64; "bool",Bool; "string",String;
  "rune",Int32; "byte",Uint8; "float32",Float32; "float64",Float64;
  "error",Handle "error"; "any",Handle "any";
  "complex64",Handle "complex64"; "complex128",Handle "complex128"
]
let rec name = function
  | Defined (_,id,_) -> id
  | Handle n -> n
  | Pointer t -> "*" ^ name t
  | NamedPtr (_,id) -> "*" ^ id
  | UntypedNil -> "untyped nil"
  | SliceTy t -> "[]" ^ name t
  | Struct _ -> "struct"
  | Array (n,t) -> Printf.sprintf "[%d]%s" n (name t)
  | ty -> fst (List.find (fun (_,t) -> t = ty) types)
let plain ty v = { ty; op = Const v }
let zero ty = match underlying ty with
  | Pointer _ | NamedPtr _ | SliceTy _ | Handle _ -> {ty; op=Nil}
  | Float32 | Float64 -> plain ty (Float 0.)
  | String -> plain ty (Bytes "")
  | Bool -> plain ty (Boolean false)
  | Array _ | Struct _ -> {ty; op=Literal []}
  | _ -> plain ty (Number Z.zero)
let runtime (e:expr) = { kind=e.ty; untyped=false; form=Runtime e }
let raw kind v = { kind; untyped=true; form=Known v }
let num n = raw Int (Number n)
let is_constant x = match x.form with Known _ | Rational _ -> true | _ -> false
let floating ty = match underlying ty with Float32 | Float64 -> true | _ -> false
let numeric ty = floating ty || integer ty
let nilable ty = match underlying ty with
  | Handle n -> Catalog.nilable n
  | Pointer _ | NamedPtr _ | SliceTy _ -> true
  | _ -> false
let float_value at ty q =
  let x = Q.to_float q in
  let x = if underlying ty=Float32 then Int32.float_of_bits (Int32.bits_of_float x) else x in
  if not (Float.is_finite x) then error at "constant overflows %s" (name ty);
  x
let rational at kind untyped q =
  if not (Q.is_real q) || Z.numbits (Q.num q)>16384 || Z.numbits (Q.den q)>16384 then
    error at "floating constant exceeds implementation limit";
  let q = if untyped then q else Q.of_float (float_value at kind q) in
  {kind;untyped;form=Rational q}
let float_literal at literal =
  let s = String.lowercase_ascii (String.concat "" (String.split_on_char '_' literal)) in
  let hex = String.starts_with ~prefix:"0x" s in
  let mantissa,exp = match String.split_on_char (if hex then 'p' else 'e') s with
    | [m] -> m,0
    | [m;e] ->
        (match int_of_string_opt e with
         | Some n when n >= -5000 && n<=5000 -> m,n
         | _ -> error at "floating exponent exceeds implementation limit")
    | _ -> error at "malformed floating literal" in
  let digits,exp = match String.split_on_char '.' mantissa with
    | [a;b] -> a^b,exp-(if hex then 4 else 1)*String.length b
    | _ -> mantissa,exp in
  if String.length digits > 5000 then error at "floating mantissa exceeds implementation limit";
  let base = Z.of_int (if hex then 2 else 10) in
  let n = try Z.of_string digits with Invalid_argument _ -> error at "invalid floating literal" in
  let scale = Z.pow base (abs exp) in
  rational at Float64 true (if exp<0 then Q.make n scale else Q.of_bigint (Z.mul n scale))
let in_range ty n =
  let bits = width ty - if signed ty then 1 else 0 in
  let limit = Z.shift_left Z.one bits in
  Z.lt n limit && Z.geq n (if signed ty then Z.neg limit else Z.zero)
let check at ty untyped = function
  | Number n when not untyped && not (in_range ty n) ->
      error at "constant %s overflows %s" (Z.to_string n) (name ty)
  | Number n when Z.numbits n > 512 -> error at "integer constant exceeds 512 bits"
  | _ -> ()
let constant at kind untyped v =
  check at kind untyped v;
  {kind; untyped; form=Known v}

(* All supported scalar types, including the predeclared ones, are named.
   An array can have an unnamed type even if its element type is named. *)
let slice_type ty = match underlying ty with SliceTy _ -> true | _ -> false
let scalar_element t = integer t || underlying t=Bool
let array_element ty = scalar_element ty ||
  match underlying ty with
  | Struct fields -> List.for_all (fun (_,t) -> scalar_element t) fields
  | _ -> false
let element_type at ty = match underlying ty with
  | SliceTy t -> t
  | _ -> error at "expected slice, got %s" (name ty)

let assignable a b =
  a=b || (underlying a=underlying b &&
           match a,b with
           | (Array _|SliceTy _|Struct _|Pointer _|NamedPtr _),_
           | _,(Array _|SliceTy _|Struct _|Pointer _|NamedPtr _) -> true
           | _ -> false)

let compatible ty t =
  assignable ty t.kind || (t.kind=UntypedNil && nilable ty) ||
  (t.untyped && (underlying ty=underlying t.kind ||
     (numeric ty && numeric t.kind && (integer ty && integer t.kind || is_constant t))))

let assign at ty t =
  if ty=UntypedNil then error at "use of untyped nil without a type";
  if not (compatible ty t) then
    error at "cannot use %s as %s" (name t.kind) (name ty);
  match t.form with
  | Runtime e when e.ty=UntypedNil -> zero ty
  | Runtime e -> if e.ty=ty then e else {ty; op=Convert e}
  | Deferred (f,_) -> f ty
  | Rational q when integer ty ->
      if not (Z.equal (Q.den q) Z.one) then error at "fractional constant used as integer";
      let v=Number (Q.num q) in check at ty false v; plain ty v
  | Rational q -> plain ty (Float (float_value at ty q))
  | Known (Number n) when floating ty -> plain ty (Float (float_value at ty (Q.of_bigint n)))
  | Known v -> check at ty false v; plain ty v
let default at t = assign at t.kind t
let text_conversion src dest =
  match underlying src,underlying dest with
  | String, SliceTy t | SliceTy t, String ->
      let elt = underlying t in
      elt=Uint8 || elt=Int32
  | _ -> false

let convert at ty t =
  if t.kind=UntypedNil && nilable ty then runtime (zero ty)
  else if text_conversion t.kind ty then runtime {ty; op=Convert (default at t)}
  else if numeric ty && numeric t.kind && (floating ty || floating t.kind) then
    (match t.form with
     | Rational q when floating ty -> rational at ty false q
     | Rational q ->
         if not (Z.equal (Q.den q) Z.one) then error at "fractional constant used as integer";
         constant at ty false (Number (Q.num q))
     | Known (Number n) -> rational at ty false (Q.of_bigint n)
     | Deferred _ when floating ty -> error at "shifted operand must be integer"
     | _ -> runtime {ty; op=Convert (default at t)})
  else if underlying ty = underlying t.kind || (integer ty && integer t.kind) then
    match t.form with
    | Rational _ -> assert false
    | Known v -> constant at ty false v
    | Deferred _ -> runtime (assign at ty t)
    | Runtime e -> runtime {ty; op=Convert e}
  else if underlying ty = String && integer t.kind then
    match t.form with
    | Known (Number n) ->
        let c = if Z.fits_int n && Uchar.is_valid (Z.to_int n)
          then Uchar.of_int (Z.to_int n) else Uchar.rep in
        let b = Buffer.create 4 in
        Buffer.add_utf_8_uchar b c;
        constant at ty false (Bytes (Buffer.contents b))
    | Deferred _ -> error at "shifted operand cannot have type string"
    | _ -> runtime {ty; op=Convert (default at t)}
  else error at "cannot convert %s to %s" (name t.kind) (name ty)

(* Shift counts have their own context. When the count is itself a shift,
   forcing its default int type can turn bit 63 into a negative count.
   Match Go 1.22 cmd/compile/internal/noder.idealType for remaining
   untyped operands, without influencing normal contextual conversions. *)
let count_kind t =
  match t.form with
  | Deferred (_,k) -> Lazy.force k
  | Known (Number n) when t.untyped && t.kind=Int && Z.sign n>=0 -> Uint
  | _ -> t.kind

let delayed ?count kind untyped f =
  let count = Option.value count ~default:(lazy kind) in
  if untyped then {kind; untyped; form=Deferred(f,count)} else runtime (f kind)

let unary at op x =
  if (op = "!" && underlying x.kind <> Bool) ||
     (op <> "!" && not (integer x.kind && List.mem op ["+";"-";"^"] ||
                         floating x.kind && List.mem op ["+";"-"])) then
    error at "operator %s not defined for %s" op (name x.kind);
  match x.form with
  | Rational q -> rational at x.kind x.untyped (if op="-" then Q.neg q else q)
  | Known (Number n) ->
      let value = match op with
        | "+" -> n | "-" -> Z.neg n
        | _ when x.untyped || signed x.kind -> Z.lognot n
        | _ -> Z.logxor n (Z.pred (Z.shift_left Z.one (width x.kind))) in
      constant at x.kind x.untyped (Number value)
  | Known (Boolean b) -> constant at x.kind x.untyped (Boolean (not b))
  | _ -> delayed ~count:(lazy (count_kind x)) x.kind x.untyped
           (fun ty -> {ty; op=Unary(op,assign at ty x)})

let shift at op a b =
  if not (integer a.kind && integer b.kind) then error at "shift requires integer operands";
  (match b.form with
   | Known (Number n) when Z.sign n < 0 -> error at "negative shift count"
   | _ -> ());
  let count = assign at (if b.untyped && is_constant b then Uint else count_kind b) b in
  match a.form, count.op with
  | Known (Number x), Const (Number n) ->
      if Z.gt n (Z.of_int 1074) then error at "constant shift count too large";
      let f = if op = "<<" then Z.shift_left else Z.shift_right in
      constant at a.kind a.untyped (Number (f x (Z.to_int n)))
  | _ -> delayed ~count:(lazy (count_kind a)) a.kind a.untyped (fun ty ->
      {ty; op=Binary(op,assign at ty a,count)})

let comparison = function "=="|"!="|"<"|"<="|">"|">=" -> true | _ -> false
let eval op x y =
  match x,y with
  | _ when op="min" || op="max" ->
      let cmp = match x,y with
        | Number a,Number b -> Z.compare a b
        | Bytes a,Bytes b -> String.compare a b
        | _ -> assert false in
      if (op="min") = (cmp<0) then x else y
  | _ when comparison op ->
      let cmp = match x,y with
        | Number a,Number b -> Z.compare a b
        | Bytes a,Bytes b -> String.compare a b
        | Boolean a,Boolean b -> Bool.compare a b
        | _ -> assert false in
      Boolean (match op with "==" -> cmp=0 | "!=" -> cmp<>0 | "<" -> cmp<0
                       | ">" -> cmp>0 | "<=" -> cmp<=0 | _ -> cmp>=0)
  | Number a, Number b ->
      Number (match op with
        | "+" -> Z.add a b | "-" -> Z.sub a b | "*" -> Z.mul a b
        | "/" -> Z.div a b | "%" -> Z.rem a b | "|" -> Z.logor a b
        | "^" -> Z.logxor a b | "&" -> Z.logand a b | "&^" -> Z.logand a (Z.lognot b)
        | _ -> assert false)
  | Bytes a, Bytes b -> Bytes (a ^ b)
  | Boolean a, Boolean b -> Boolean (if op="&&" then a && b else a || b)
  | _ -> assert false

let float_binary at op a b =
  let untyped = a.untyped && b.untyped in
  let kind = if untyped then Float64 else if a.untyped then b.kind else a.kind in
  if not (numeric kind && compatible kind a && compatible kind b) then
    error at "incompatible numeric operands";
  if not (comparison op || List.mem op ["+";"-";"*";"/";"min";"max"]) then
    error at "invalid floating-point operation %s" op;
  let value x =
    let q = match x.form with Rational q -> q | Known (Number n) -> Q.of_bigint n | _ -> assert false in
    if untyped then q else if floating kind then Q.of_float (float_value at kind q)
    else (ignore (assign at kind x); q) in
  if op="/" && is_constant b && Q.equal (value b) Q.zero then error at "division by zero";
  if is_constant a && is_constant b then (
    let x = value a and y = value b in
    if comparison op then
      let c = Q.compare x y in
      raw Bool (Boolean (match op with "==" -> c=0 | "!=" -> c<>0 | "<" -> c<0
                        | "<=" -> c<=0 | ">" -> c>0 | _ -> c>=0))
    else if integer kind then constant at kind false (eval op (Number (Q.num x)) (Number (Q.num y)))
    else rational at kind untyped (match op with
      | "+" -> Q.add x y | "-" -> Q.sub x y | "*" -> Q.mul x y | "/" -> Q.div x y
      | "min" -> Q.min x y | _ -> Q.max x y))
  else
    let x = assign at kind a and y = assign at kind b in
    if comparison op then delayed Bool true (fun ty -> {ty;op=Binary(op,x,y)})
    else runtime {ty=kind;op=Binary(op,x,y)}

let binary at op a b =
  if op = "<<" || op = ">>" then shift at op a b else (
    if floating a.kind || floating b.kind then float_binary at op a b else
    let untyped = a.untyped && b.untyped in
    let kind =
      if assignable a.kind b.kind then a.kind
      else if untyped && integer a.kind && integer b.kind then Int32
      else if compatible a.kind b then a.kind
      else if compatible b.kind a then b.kind
      else error at "mismatched types %s and %s" (name a.kind) (name b.kind) in
    let valid = match underlying kind with
      | UntypedNil -> false
      | SliceTy _ | Handle _ -> (op="==" || op="!=") && (a.kind=UntypedNil || b.kind=UntypedNil)
      | Pointer _ | NamedPtr _ | Array _ | Struct _ -> op="==" || op="!="
      | Bool -> List.mem op ["&&";"||";"==";"!="]
      | String -> comparison op || List.mem op ["+";"min";"max"]
      | _ -> comparison op || List.mem op ["+";"-";"*";"/";"%";"&";"|";"^";"&^";"min";"max"] in
    if not valid then error at "invalid operation %s %s %s" (name kind) op (name kind);
    (match op,b.form with
     | ("/"|"%"),Known (Number n) when Z.equal n Z.zero -> error at "division by zero"
     | _ -> ());
    let cmp = comparison op in
    match a.form,b.form with
    | Known x, Known y ->
        check at kind untyped x; check at kind untyped y;
        (match x,y with
         | Bytes a,Bytes b when op="+" && String.length a + String.length b > 16 * 1024 * 1024 ->
             error at "constant string exceeds implementation limit of 16 MiB"
         | _ -> ());
        constant at (if cmp then Bool else kind) (untyped || cmp) (eval op x y)
    | _ ->
        let count = lazy (
          if cmp then Bool else if kind=Int32 then Int32 else
          let left = count_kind a and right = count_kind b in
          if left<>right then error at "mismatched shift count types %s and %s"
            (name left) (name right);
          left) in
        delayed ~count (if cmp then Bool else kind) (untyped || cmp) (fun ty ->
          let arg = if cmp then kind else ty in
          {ty; op=Binary(op,assign at arg a,assign at arg b)}))

(* len/cap of an array are constants when the operand contains no
   non-constant calls. In that case even a panicking index is not evaluated. *)
let rec contains_call x =
  match x.op with
  | Const _ | Load _ | Nil | Callback _ -> false
  | Allocate _ | Make _ | Cap _ | Append _ | AppendSlice _ | Copy _ -> true
  | View (s,lo,hi,m) -> contains_call s ||
      List.exists (Option.fold ~none:false ~some:contains_call) [lo;hi;m]
  | Binary (("min"|"max"),_,_) | Unary (("min"|"max"),_) -> true
  | Literal elements -> List.exists (fun (_,e) -> contains_call e) elements
  | Address a | Deref a | Unary (_,a) | Convert a | Field (a,_) -> contains_call a
  | Index (a,b) | Decode (a,b) | DecodeWidth (a,b) | Binary (_,a,b) ->
      contains_call a || contains_call b
  | Slice (s,lo,hi) -> contains_call s || Option.fold ~none:false ~some:contains_call lo ||
      Option.fold ~none:false ~some:contains_call hi
  | Len _ | Call _ | Before _ -> true

let length at s =
  let size n = constant at Int false (Number (Z.of_int n)) in
  match underlying s.kind,s.form with
  | String, Known (Bytes x) -> size (String.length x)
  | Array (n,_),Runtime e when not (contains_call e) -> size n
  | (Array _|String|SliceTy _),_ -> runtime {ty=Int; op=Len (default at s)}
  | _ -> error at "len unsupported for %s" (name s.kind)

let index at s i =
  let ty = match underlying s.kind with
    | String -> Uint8 | Array (_,t) | SliceTy t -> t
    | _ -> error at "invalid index operation" in
  if not (integer i.kind) then error at "index must be an integer";
  let idx = if i.untyped && is_constant i then assign at Int i else default at i in
  (match idx.op with
   | Const (Number n) ->
       if Z.sign n < 0 || not (in_range Int n) then error at "invalid constant index";
       (match underlying s.kind,s.form with
        | Array (count,_),_ when Z.geq n (Z.of_int count) -> error at "array index out of bounds"
        | _,Known (Bytes b) when Z.geq n (Z.of_int (String.length b)) -> error at "index out of bounds"
        | _ -> ())
   | _ -> ());
  runtime {ty; op=Index(default at s,idx)}

let bound at t =
  if not (integer t.kind) then error at "slice bound must be an integer";
  let i = if t.untyped && is_constant t then assign at Int t else default at t in
  (match i.op with
   | Const (Number n) when Z.sign n < 0 || not (in_range Int n) -> error at "invalid slice bound"
   | _ -> ());
  i

let ordered at a b =
  match a,b with
  | Some {op=Const (Number a);_}, Some {op=Const (Number b);_} when Z.gt a b ->
      error at "invalid slice bounds"
  | _ -> ()

let slice at s lo hi limit =
  let lo = Option.map (bound at) lo and hi = Option.map (bound at) hi
  and limit = Option.map (bound at) limit in
  ordered at lo hi; ordered at hi limit; ordered at lo limit;
  let source = default at s in
  match underlying s.kind with
  | String ->
      if limit<>None then error at "cannot use three-index slice of string";
      (match s.form with
       | Known (Bytes b) ->
           let last = Some (plain Int (Number (Z.of_int (String.length b)))) in
           ordered at lo last; ordered at hi last
       | _ -> ());
      runtime {ty=s.kind; op=Slice(source,lo,hi)}
  | SliceTy _ -> runtime {ty=s.kind; op=View(source,lo,hi,limit)}
  | Array (n,elem) ->
      if not (scalar_element elem) then error at "slicing arrays of structs is unsupported";
      (match source.op with
       | Load _ -> ()
       | _ -> error at "array is not addressable");
      let end_ = Some (plain Int (Number (Z.of_int n))) in
      List.iter (fun b -> ordered at b end_) [lo;hi;limit];
      runtime {ty=SliceTy elem; op=View(source,lo,hi,limit)}
  | _ -> error at "unsupported slice of %s" (name s.kind)
