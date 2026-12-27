(* Lower typed, structured Ir to LLVM 18 IR. All user symbols stay internal.
   Only fixed-width scalars and pointers cross the C runtime boundary. *)
open Ir
open Printf

(* PE/COFF has no portable equivalent to ELF's optional weak references.
   Pass the allocation hooks at startup if this module links the SDK. *)
let hooks =
  if Sys.win32 then
    {|declare void @gocaml_runtime_init(ptr, ptr)
declare i64 @gocaml_backing(i64)
declare void @gocaml_unpin(i64)
|}
  else "declare extern_weak void @gocaml_unpin(i64)\n"

let prelude = {|source_filename = "gocaml"
target triple = "|} ^ Target.triple ^ {|"

%str = type { ptr, i64 }
%slice = type { ptr, i64, i64, i64 }
declare void @gc_make(ptr, i64, i64, i64)
declare void @gc_fresh(ptr, i64)
declare void @gc_view(ptr, i64, i64, i64, i32)
declare void @gc_append(ptr, ptr, i64, i64)
declare i64 @gc_copy(ptr, i64, ptr, i64, i64)
declare void @gc_clear(ptr, i64, i64)
declare void @gc_to_slice(ptr, ptr, i64, i64)
declare ptr @gc_from_slice(ptr, i64, i64, ptr)
declare void @gc_negshift() noreturn
declare void @gc_divzero() noreturn
declare void @gc_nil() noreturn
declare ptr @gc_alloc_cell(i64, ptr)
declare void @gc_print_pointer(i32, ptr)
declare void @gc_panic_exit() noreturn
declare void @gc_bounds(i64, i64, i32) noreturn
declare void @gc_retain(ptr)
declare void @gc_release(ptr)
declare ptr @gc_concat(ptr, i64, ptr, i64)
declare ptr @gc_slice(ptr, i64, i64, i64, i32, i32)
declare i32 @gc_compare(ptr, i64, ptr, i64)
declare ptr @gc_encode(i64, ptr)
declare i64 @gc_decode(ptr, i64, i32)
declare void @gc_print_string(i32, ptr, i64)
declare void @gc_print_int(i32, i64)
declare void @gc_print_uint(i32, i64)
declare void @gc_print_bool(i32, i32)
declare void @gc_print_char(i32, i32)
declare void @gc_flush(i32)
declare void @gocaml_call(ptr, i64, ptr, i64, ptr, i64)
declare void @gocaml_retain(i64)
declare void @gocaml_release(i64)
|} ^ hooks ^ {|declare void @gocaml_import(ptr, ptr, i64, i64, ptr, i64, ptr)
declare float @llvm.minimum.f32(float, float)
declare float @llvm.maximum.f32(float, float)
declare double @llvm.minimum.f64(double, double)
declare double @llvm.maximum.f64(double, double)

define internal %str @from_rune(i64 %value) {
entry:
  %len = alloca i64
  %data = call ptr @gc_encode(i64 %value, ptr %len)
  %size = load i64, ptr %len
  %tmp = insertvalue %str poison, ptr %data, 0
  %result = insertvalue %str %tmp, i64 %size, 1
  ret %str %result
}
|}

let rec llvm_type = function
  | UntypedNil | Defined _ -> invalid_arg "unresolved type reached LLVM lowering"
  | SliceTy (Defined _ | UntypedNil) -> invalid_arg "unresolved slice element type"
  | SliceTy _ -> "%slice"
  | Pointer _ | NamedPtr _ -> "ptr"
  | Struct fields ->
      "{ " ^ String.concat ", " (List.map (fun (_,t) -> llvm_type t) fields) ^ " }"
  | Array (_, Struct fields)
    when not (List.for_all (fun (_,ty) -> integer ty || ty = Bool) fields) ->
      invalid_arg "array struct fields must be integers or booleans"
  | Array (n, elem) -> sprintf "[%d x %s]" n (llvm_type elem)
  | Bool -> "i1"
  | String -> "%str"
  | Float32 -> "float"
  | Float64 -> "double"
  | Handle _ -> "i64"
  | ty -> sprintf "i%d" (width ty)

let result_type = function
  | [] -> "void"
  | [ty] -> llvm_type ty
  | tys -> "{ " ^ String.concat ", " (List.map llvm_type tys) ^ " }"

let symbol name =
  let b = Buffer.create 32 in
  Buffer.add_string b "@go.";
  String.iter (fun c -> bprintf b "%02x" (Char.code c)) name;
  Buffer.contents b

let slot v = (if v.global then "@g" else "%v") ^ string_of_int v.id

(* Array slices share a backing descriptor. Native addresses instead
   escape into stable cells. A field address keeps the entire root alive,
   while &p.field for a pointer p needs only the existing pointee. *)
let storage_uses program =
  let found = Hashtbl.create 8 and escaped = Hashtbl.create 8 in
  let rec mark x = match x.op with
    | Load v when not v.global -> Hashtbl.replace escaped v.id ()
    | Field (base,_) -> mark base
    | _ -> () in
  let rec expr e = match e.op with
    | Load _ | Const _ | Callback _ | Nil -> ()
    | Address x -> mark x; expr x
    | Allocate x | Deref x | Len x | Cap x | Unary (_,x) | Convert x | Field (x,_) -> expr x
    | Binary (_,x,y) | AppendSlice (x,y) | Copy (x,y) | Index (x,y)
    | Decode (x,y) | DecodeWidth (x,y) -> expr x; expr y
    | Make (n,m) -> expr n; Option.iter expr m
    | Literal items -> List.iter (fun (_,x) -> expr x) items
    | Call (_,args) -> List.iter expr args
    | Before (_,_,args,x) | Append (x,args) -> expr x; List.iter expr args
    | Slice (x,l,h) -> expr x; List.iter (Option.iter expr) [l;h]
    | View (x,l,h,m) ->
        (match x.ty,x.op with
         | Array _, Load v -> Hashtbl.replace found v.id ()
         | Array _, _ -> invalid_arg "slice of an unaddressable array"
         | _ -> expr x);
        List.iter (Option.iter expr) [l;h;m]
  in
  let rhs = function Values xs | Multi (_,xs,_) -> List.iter expr xs in
  let target = function
    | Slot _ -> ()
    | Place x -> expr x
    | Element (_,i) -> expr i
    | SliceElement (x,i) -> expr x; expr i
  in
  let rec block stmts = List.iter (function
    | Fresh _ | Break _ | Continue _ | Bridge _ -> ()
    | Set (_,r) | Return r -> rhs r
    | Assign (lhs,r) -> List.iter (Option.iter target) lhs; rhs r
    | Update (_,i,_,y) -> expr i; expr y
    | SliceUpdate (x,i,_,y) -> expr x; expr i; expr y
    | PlaceUpdate (x,_,y) -> expr x; expr y
    | Clear x | Panic (_,x) -> expr x
    | Invoke (_,xs,_) | Output (_,xs) -> List.iter expr xs
    | If (x,yes,no) -> expr x; block yes; block no
    | Loop (test,body,post) -> Option.iter expr test; block body; block post
    | Switch arms -> List.iter (fun (test,body,_) -> Option.iter expr test; block body) arms
  ) stmts in
  List.iter (fun fn -> block fn.body) program.funcs;
  found,escaped

type builder = {
  optimize : bool;
  viewed : (int,unit) Hashtbl.t;
  escaped : (int,unit) Hashtbl.t;
  layouts : (int * typ) list;
  drops : (typ,string) Hashtbl.t;
  data : Buffer.t;
  entry : Buffer.t;
  code : Buffer.t;
  mutable serial : int;
  mutable current : string;
  mutable closed : bool;
}

let fresh b prefix =
  b.serial <- b.serial + 1;
  prefix ^ string_of_int b.serial

let start b label =
  if not b.closed then invalid_arg "unterminated LLVM block";
  bprintf b.code "%s:\n" label;
  b.current <- label;
  b.closed <- false

let instr b fmt =
  if b.closed then invalid_arg "instruction after LLVM terminator";
  bprintf b.code ("  " ^^ fmt ^^ "\n")

let temp b fmt =
  let reg = fresh b "%r" in
  ksprintf (fun value -> instr b "%s = %s" reg value; reg) fmt

let finish b fmt =
  ksprintf (fun value -> instr b "%s" value; b.closed <- true) fmt

let jump b label = finish b "br label %%%s" label
let branch b cond yes no = finish b "br i1 %s, label %%%s, label %%%s" cond yes no
let fallthrough b label = if not b.closed then jump b label

let panic_if b test fmt =
  ksprintf (fun call ->
    let fail = fresh b "panic" and ok = fresh b "ok" in
    branch b test fail ok;
    start b fail;
    instr b "call void %s" call;
    finish b "unreachable";
    start b ok) fmt

let literal b s =
  if s = "" then "zeroinitializer" else
  let name = fresh b "@str." in
  let len = String.length s in
  (* The static reference count precedes the bytes in a single array. *)
  bprintf b.data "%s = private unnamed_addr constant [%d x i8] c\"" name (len + 8);
  for _ = 1 to 8 do Buffer.add_string b.data "\\00" done;
  String.iter (fun c -> bprintf b.data "\\%02X" (Char.code c)) s;
  Buffer.add_string b.data "\"\n";
  sprintf "{ ptr getelementptr (i8, ptr %s, i64 8), i64 %d }" name len

let data b str = temp b "extractvalue %%str %s, 0" str
let length b str = temp b "extractvalue %%str %s, 1" str

let make_string b ptr len =
  let partial = temp b "insertvalue %%str poison, ptr %s, 0" ptr in
  temp b "insertvalue %%str %s, i64 %s, 1" partial len

(* Every computed string, slice or handle owns one reference. A read duplicates ownership.
   Calls transfer arguments to parameter slots. Stores and returns move
   references, and all other consumers release them after use. *)
let rec managed = function
  | String | SliceTy _ | Handle _ -> true
  | Struct fields -> List.exists (fun (_, ty) -> managed ty) fields
  | _ -> false

let field b ty value index =
  temp b "extractvalue %s %s, %d" (llvm_type ty) value index
let field_address b ty ptr index =
  temp b "getelementptr %s, ptr %s, i32 0, i32 %d" (llvm_type ty) ptr index
let owner b ty value = field b ty value 0

let rec ownership b action ty value = match ty with
  (* A literal nil has no owner. In particular error(nil) can appear
     in a module without any SDK calls, variables or function signatures. *)
  | Handle _ when value = "zeroinitializer" -> ()
  | Handle _ -> instr b "call void @gocaml_%s(i64 %s)" action value
  | String | SliceTy _ ->
      instr b "call void @gc_%s(ptr %s)" action (owner b ty value)
  | Struct fields ->
      List.iteri (fun index (_,t) ->
        if managed t then ownership b action t (field b ty value index)
      ) fields
  | _ -> ()

let retain b ty value = ownership b "retain" ty value
let release b (ty, value) = ownership b "release" ty value

let allocate_cell b ty =
  let drop = if not (managed ty) then "null" else
    match Hashtbl.find_opt b.drops ty with
    | Some name -> name
    | None ->
        let name = fresh b "@drop.cell." in
        Hashtbl.add b.drops ty name;
        name in
  temp b "call ptr @gc_alloc_cell(i64 ptrtoint (ptr getelementptr (%s, ptr null, i32 1) to i64), ptr %s)"
    (llvm_type ty) drop

let checked_pointer b ptr =
  panic_if b (temp b "icmp eq ptr %s, null" ptr) "@gc_nil()";
  ptr

let escaped b v = Hashtbl.mem b.escaped v.id
let boxed b v = Hashtbl.mem b.viewed v.id
let storage b (v : var) =
  if escaped b v then "ptr" else if boxed b v then "%slice" else llvm_type v.ty
let descriptor b v = temp b "load %%slice, ptr %s" (slot v)
let address b v =
  if escaped b v then temp b "load ptr, ptr %s" (slot v)
  else if boxed b v then temp b "extractvalue %%slice %s, 0" (descriptor b v)
  else slot v

let load b (v : var) = temp b "load %s, ptr %s" (llvm_type v.ty) (address b v)

let drop_slot b (v : var) =
  if managed v.ty then release b (v.ty, load b v)

(* Assignment overwrites a boxed array in place. Only rebinding or leaving
   scope may release its backing, which may still be owned by escaped slices. *)
let release_storage b (v : var) =
  if escaped b v then () (* cell owns this value until shutdown *)
  else if boxed b v then (
    let root = address b v in
    instr b "call void @gc_release(ptr %s)" root)
  else drop_slot b v

let store b (v : var) value =
  instr b "store %s %s, ptr %s" (llvm_type v.ty) value (address b v)

let cast_int b src dst value =
  let from_bits = width src and to_bits = width dst in
  if from_bits = to_bits then value else
  let op = if from_bits > to_bits then "trunc" else if signed src then "sext" else "zext" in
  temp b "%s i%d %s to i%d" op from_bits value to_bits

let predicate is_signed = function
  | "==" -> "eq" | "!=" -> "ne"
  | "<" -> if is_signed then "slt" else "ult"
  | ">" -> if is_signed then "sgt" else "ugt"
  | "<=" -> if is_signed then "sle" else "ule"
  | ">=" -> if is_signed then "sge" else "uge"
  | op -> invalid_arg ("invalid comparison " ^ op)

let division b ty op lhs rhs =
  let t = llvm_type ty in
  let zero = temp b "icmp eq %s %s, 0" t rhs in
  panic_if b zero "@gc_divzero()";
  let suffix = if op = "/" then "div" else "rem" in
  if not (signed ty) then temp b "u%s %s %s, %s" suffix t lhs rhs else
  (* Both sdiv and srem are undefined on MIN / -1. Dividing by +1
     instead and negating the quotient also handles MIN by wraparound. *)
  let neg = temp b "icmp eq %s %s, -1" t rhs in
  let safe = temp b "select i1 %s, %s 1, %s %s" neg t t rhs in
  let value = temp b "s%s %s %s, %s" suffix t lhs safe in
  if op = "%" then value else
  let opposite = temp b "sub %s 0, %s" t lhs in
  temp b "select i1 %s, %s %s, %s %s" neg t opposite t value

let shift b ty op lhs count_ty rhs =
  let count = cast_int b count_ty Uint64 rhs in
  if signed count_ty then
    panic_if b (temp b "icmp slt i64 %s, 0" count) "@gc_negshift()";
  let t = llvm_type ty and bits = width ty in
  (* Check before narrowing the count. LLVM shifts by >= width are poison. *)
  let large = temp b "icmp uge i64 %s, %d" count bits in
  let safe = temp b "select i1 %s, i64 %d, i64 %s" large (bits - 1) count in
  let amount = cast_int b Uint64 ty safe in
  if op = ">>" && signed ty then temp b "ashr %s %s, %s" t lhs amount else
  let instr_name = if op = "<<" then "shl" else "lshr" in
  let value = temp b "%s %s %s, %s" instr_name t lhs amount in
  temp b "select i1 %s, %s 0, %s %s" large t t value

let string_binary b op lhs rhs =
  let a = data b lhs and alen = length b lhs in
  let c = data b rhs and clen = length b rhs in
  let args = sprintf "ptr %s, i64 %s, ptr %s, i64 %s" a alen c clen in
  let consume value =
    instr b "call void @gc_release(ptr %s)" a;
    instr b "call void @gc_release(ptr %s)" c;
    value
  in
  if op = "+" then (
    let ptr = temp b "call ptr @gc_concat(%s)" args in
    let len = temp b "add i64 %s, %s" alen clen in
    consume (make_string b ptr len))
  else (
    let cmp = temp b "call i32 @gc_compare(%s)" args in
    match op with
    | "min" | "max" ->
        let pred = if op = "min" then "slt" else "sgt" in
        let test = temp b "icmp %s i32 %s, 0" pred cmp in
        let other = temp b "select i1 %s, ptr %s, ptr %s" test c a in
        instr b "call void @gc_release(ptr %s)" other;
        temp b "select i1 %s, %%str %s, %%str %s" test lhs rhs
    | _ -> consume (temp b "icmp %s i32 %s, 0" (predicate true op) cmp))

let floating = function Float32 | Float64 -> true | _ -> false

(* LLVM hexadecimal float literals encode the exact value in binary64
   even for float operands. Round to binary32 before spelling the bits. *)
let float_literal ty value =
  let rounded = if ty = Float32 then Int32.float_of_bits (Int32.bits_of_float value)
                else value in
  sprintf "0x%016LX" (Int64.bits_of_float rounded)

let float_binary b op ty lhs rhs =
  let t = llvm_type ty in
  let arithmetic name = temp b "%s %s %s, %s" name t lhs rhs in
  match op with
  | "+" -> arithmetic "fadd" | "-" -> arithmetic "fsub"
  | "*" -> arithmetic "fmul" | "/" -> arithmetic "fdiv"
  | "min" | "max" ->
      temp b "call %s @llvm.%simum.f%d(%s %s, %s %s)" t op (width ty) t lhs t rhs
  | _ ->
      let pred = match op with
        | "==" -> "oeq" | "!=" -> "une" | "<" -> "olt" | ">" -> "ogt"
        | "<=" -> "ole" | ">=" -> "oge"
        | _ -> invalid_arg ("invalid floating-point operator " ^ op) in
      temp b "fcmp %s %s %s, %s" pred t lhs rhs

(* LLVM fptosi produces poison outside its range. Guard the input and
   reproduce amd64's indefinite signed result for NaN and overflow. Narrow
   conversions first use a signed register, then truncate. For uint64 the
   upper half is converted after subtracting exactly 2^63. *)
let float_to_int b src dst value =
  let t = llvm_type src in
  let register = match dst with
    | Int8 | Uint8 | Int16 | Uint16 | Int32 -> Int32
    | _ -> Int64 in
  let r = llvm_type register in
  let limit = Float.ldexp 1. (width register - 1) in
  let high, input =
    if width dst = 64 && not (signed dst) then (
      let bound = float_literal src limit in
      let high = temp b "fcmp oge %s %s, %s" t value bound in
      let reduced = temp b "fsub %s %s, %s" t value bound in
      Some high, temp b "select i1 %s, %s %s, %s %s" high t reduced t value)
    else None, value in
  let above = temp b "fcmp oge %s %s, %s" t input (float_literal src (-.limit)) in
  let below = temp b "fcmp olt %s %s, %s" t input (float_literal src limit) in
  let valid = temp b "and i1 %s, %s" above below in
  let safe = temp b "select i1 %s, %s %s, %s %s" valid t input t (float_literal src (-.limit)) in
  let result = temp b "fptosi %s %s to %s" t safe r in
  match high with
  | None -> cast_int b register dst result
  | Some high ->
      let top = temp b "select i1 %s, i64 -9223372036854775808, i64 0" high in
      temp b "or i64 %s, %s" result top

let binary b op ty lhs rhs_ty rhs =
  if ty = String then string_binary b op lhs rhs else
  if floating ty then float_binary b op ty lhs rhs else
  let t = llvm_type ty in
  let simple name = temp b "%s %s %s, %s" name t lhs rhs in
  match op with
  | "+" -> simple "add" | "-" -> simple "sub" | "*" -> simple "mul"
  | "/" | "%" -> division b ty op lhs rhs
  | "&" -> simple "and" | "|" -> simple "or" | "^" -> simple "xor"
  | "&^" ->
      let inv = temp b "xor %s %s, -1" t rhs in
      temp b "and %s %s, %s" t lhs inv
  | "<<" | ">>" -> shift b ty op lhs rhs_ty rhs
  | "min" | "max" ->
      let pred = predicate (signed ty) (if op = "min" then "<" else ">") in
      let test = temp b "icmp %s %s %s, %s" pred t lhs rhs in
      temp b "select i1 %s, %s %s, %s %s" test t lhs t rhs
  | other -> temp b "icmp %s %s %s, %s" (predicate (signed ty) other) t lhs rhs

let typed (ty, value) = llvm_type ty ^ " " ^ value

(* Array values are LLVM aggregates. Dynamic element access needs an
   address. Put scratch storage in the entry block even if evaluated inside
   a loop, so iterations cannot grow the stack. *)
let scratch b ty =
  let reg = fresh b "%scratch" in
  bprintf b.entry "  %s = alloca %s\n" reg (llvm_type ty);
  reg

let spill b ty value =
  let reg = scratch b ty in
  instr b "store %s %s, ptr %s" (llvm_type ty) value reg;
  reg

let array_type = function
  | Array (n, elem) -> n, elem
  | _ -> invalid_arg "expected an array"

let element_address b ty base index =
  temp b "getelementptr %s, ptr %s, i64 0, i64 %s" (llvm_type ty) base index

let element b ty base index =
  let _, elem = array_type ty in
  let addr = element_address b ty base index in
  temp b "load %s, ptr %s" (llvm_type elem) addr

let checked_address b ty base (index, is_signed) =
  let n, _ = array_type ty in
  let outside = temp b "icmp uge i64 %s, %d" index n in
  panic_if b outside "@gc_bounds(i64 %s, i64 %d, i32 %d)" index n is_signed;
  element_address b ty base index

let indexed_loop b count_limit visit =
  let nonempty = temp b "icmp ne i64 %s, 0" count_limit in
  let enter = b.current and body = fresh b "items" in
  let step = fresh b "next" and done_ = fresh b "end_items" in
  let count = fresh b "%pos" in
  branch b nonempty body done_;
  start b body;
  let i = temp b "phi i64 [ 0, %%%s ], [ %s, %%%s ]" enter count step in
  visit i;
  jump b step;
  start b step;
  instr b "%s = add i64 %s, 1" count i;
  let more = temp b "icmp ult i64 %s, %s" count count_limit in
  branch b more body done_;
  start b done_

let array_loop b n visit =
  if n > 0 then indexed_loop b (string_of_int n) visit

let compare_aggregate b op visit =
  let different = fresh b "different" and equal = fresh b "equal" in
  let join = fresh b "compared" in
  visit different;
  jump b equal;
  start b different;
  jump b join;
  start b equal;
  jump b join;
  start b join;
  temp b "phi i1 [ %b, %%%s ], [ %b, %%%s ]" (op = "==") equal (op = "!=") different

let compare_member b different ty x y =
  let same = if ty = String then (
    let cmp = temp b "call i32 @gc_compare(ptr %s, i64 %s, ptr %s, i64 %s)"
      (data b x) (length b x) (data b y) (length b y) in
    temp b "icmp eq i32 %s, 0" cmp)
  else temp b "icmp eq %s %s, %s" (llvm_type ty) x y in
  let next = fresh b "same" in
  branch b same next different;
  start b next

(* Compare fields in declaration order, skipping blank fields and padding.
   Nested array elements jump directly to the enclosing mismatch block. *)
let rec compare_fields b different ty fields lhs rhs =
  List.iteri (fun index (name,t) ->
    if name <> "_" then (
      let x = field b ty lhs index and y = field b ty rhs index in
      match t with
      | Struct nested -> compare_fields b different t nested x y
      | _ -> compare_member b different t x y)
  ) fields

let compare_arrays b op ty lhs rhs =
  let n, elem = array_type ty in
  if n = 0 then string_of_bool (op = "==") else
  let a = spill b ty lhs and c = spill b ty rhs in
  compare_aggregate b op (fun different ->
    array_loop b n (fun i ->
      let x = element b ty a i and y = element b ty c i in
      match elem with
      | Struct fields -> compare_fields b different elem fields x y
      | _ -> compare_member b different elem x y))

let compare_structs b op ty fields lhs rhs =
  let result = compare_aggregate b op (fun different ->
    compare_fields b different ty fields lhs rhs) in
  release b (ty,lhs);
  release b (ty,rhs);
  result

let assign b destinations vs =
  List.iter2 (fun target ((_, value) as v) ->
    match target with
    | None -> release b v
    | Some dest -> drop_slot b dest; store b dest value
  ) destinations vs

(* Descriptors own the base address, independent of the visible offset.
   Scratch descriptors are borrowed by the C runtime. Make produces a new
   owner, View forwards it, and Append consumes and replaces it on growth. *)
let slice_element = function
  | SliceTy elem when integer elem || elem = Bool -> elem
  | _ -> invalid_arg "invalid slice element"

let element_size ty =
  let elem = slice_element ty in
  if elem = Bool then 1 else width elem / 8

let initialize_storage b v =
  if escaped b v then
    instr b "store ptr %s, ptr %s" (allocate_cell b v.ty) (slot v)
  else if boxed b v then (
    let n, elem = array_type v.ty in
    instr b "call void @gc_make(ptr %s, i64 %d, i64 %d, i64 %d)"
      (slot v) n n (element_size (SliceTy elem)))

let slice_len b value = temp b "extractvalue %%slice %s, 2" value
let capacity b value = temp b "extractvalue %%slice %s, 3" value
let slice_address b ty value index =
  let base = owner b ty value in
  let offset = temp b "extractvalue %%slice %s, 1" value in
  let pos = temp b "add i64 %s, %s" offset index in
  temp b "getelementptr %s, ptr %s, i64 %s" (llvm_type (slice_element ty)) base pos

let checked_slice_address b ty value (index,is_signed) =
  let len = slice_len b value in
  let outside = temp b "icmp uge i64 %s, %s" index len in
  panic_if b outside "@gc_bounds(i64 %s, i64 %s, i32 %d)" index len is_signed;
  slice_address b ty value index

let make_slice b ty len cap =
  let dst = scratch b ty in
  instr b "call void @gc_make(ptr %s, i64 %s, i64 %s, i64 %d)" dst len cap (element_size ty);
  temp b "load %%slice, ptr %s" dst

let append b ty value source n =
  let dst = spill b ty value in
  instr b "call void @gc_append(ptr %s, ptr %s, i64 %s, i64 %d)"
    dst source n (element_size ty);
  temp b "load %%slice, ptr %s" dst

(* A leaf integer/boolean cannot call user code or overwrite a slot. *)
let scalar_leaf e = match e.op with
  | Load _ | Const _ -> integer e.ty || e.ty = Bool
  | _ -> false

let rec expression b expr =
  (match expr.ty with
   | UntypedNil | Defined _ | Array (_, Defined _) | SliceTy (Defined _ | UntypedNil) -> invalid_arg "defined expression reached LLVM lowering"
   | _ -> ());
  match expr.op with
  | Const (Number z) -> Z.to_string z
  | Const (Boolean v) -> string_of_bool v
  | Const (Bytes s) -> literal b s
  | Const (Float x) -> float_literal expr.ty x
  | Callback name ->
      if expr.ty <> Uintptr then invalid_arg "invalid callback pointer type";
      temp b "ptrtoint ptr %s to i64" (symbol name)
  | Nil -> "zeroinitializer"
  | Address x -> prepare_place b x ()
  | Deref x ->
      let addr = checked_pointer b (expression b x) in
      let result = temp b "load %s, ptr %s" (llvm_type expr.ty) addr in
      retain b expr.ty result;
      result
  | Allocate x ->
      let value = expression b x in
      let ptr = allocate_cell b x.ty in
      instr b "store %s %s, ptr %s" (llvm_type x.ty) value ptr;
      ptr
  | Make (len,cap) ->
      let len = fst (evaluate_index b len) in
      let cap = match cap with None -> len | Some e -> fst (evaluate_index b e) in
      make_slice b expr.ty len cap
  | Field (x,index) ->
      let value = expression b x in
      let result = field b x.ty value index in
      retain b expr.ty result;
      release b (x.ty,value);
      result
  | Literal elements when (match expr.ty with Struct _ -> true | _ -> false) ->
      let fields = match expr.ty with Struct fields -> Array.of_list fields | _ -> assert false in
      if elements = [] then "zeroinitializer" else (
        (* All live fields move into the loaded aggregate. This scratch slot
           owns no extra reference and is reset before every use. *)
        let ptr = spill b expr.ty "zeroinitializer" in
        List.iter (fun (index,e) ->
          let member = expression b e in
          if fst fields.(index) = "_" then release b (e.ty,member)
          else (
            let addr = field_address b expr.ty ptr index in
            instr b "store %s %s, ptr %s" (llvm_type e.ty) member addr)
        ) elements;
        temp b "load %s, ptr %s" (llvm_type expr.ty) ptr)
  | Literal elements when (match expr.ty with SliceTy _ -> true | _ -> false) ->
      let count = List.fold_left (fun n (i,_) -> max n (i+1)) 0 elements in
      let len = string_of_int count in
      let value = make_slice b expr.ty len len in
      List.iter (fun (i,e) ->
        let item = expression b e in
        let addr = slice_address b expr.ty value (string_of_int i) in
        instr b "store %s %s, ptr %s" (llvm_type e.ty) item addr
      ) elements;
      value
  | View (x,lo,hi,m) ->
      let value, array_flag = match x.ty,x.op with
        | Array _, Load v when boxed b v ->
            let desc = descriptor b v in
            retain b expr.ty desc;
            desc,16
        | SliceTy _,_ -> expression b x,0
        | _ -> invalid_arg "invalid view source"
      in
      let bound default = function
        | None -> default (), 0
        | Some e -> evaluate_index b e
      in
      let lo, ls = bound (fun () -> "0") lo in
      let hi, hs = bound (fun () -> slice_len b value) hi in
      let limit, ms = bound (fun () -> capacity b value) m in
      let flags = ls + 2*hs + 4*ms + 8*Bool.to_int (Option.is_some m) + array_flag in
      let ptr = spill b expr.ty value in
      instr b "call void @gc_view(ptr %s, i64 %s, i64 %s, i64 %s, i32 %d)"
        ptr lo hi limit flags;
      temp b "load %%slice, ptr %s" ptr
  | Append (x,xs) ->
      let value = expression b x in
      let elem = slice_element x.ty in
      let count = List.length xs in
      if count = 0 then value else (
        let ty = Array (count,elem) in
        let buf = scratch b ty in
        List.iteri (fun index e ->
          let item = expression b e in
          let addr = element_address b ty buf (string_of_int index) in
          instr b "store %s %s, ptr %s" (llvm_type elem) item addr
        ) xs;
        append b x.ty value buf (string_of_int count))
  | (AppendSlice (x,y) | Copy (x,y)) as op ->
      let source_elem = if y.ty = String then Uint8 else slice_element y.ty in
      if slice_element x.ty <> source_elem then invalid_arg "slice element mismatch";
      let dest = expression b x in
      let src = expression b y in
      let data, n = if y.ty = String then data b src, length b src
        else slice_address b y.ty src "0", slice_len b src in
      let result = match op with
        | AppendSlice _ -> append b x.ty dest data n
        | _ ->
            let ptr = slice_address b x.ty dest "0" and len = slice_len b dest in
            let copied = temp b "call i64 @gc_copy(ptr %s, i64 %s, ptr %s, i64 %s, i64 %d)"
              ptr len data n (element_size x.ty) in
            release b (x.ty,dest);
            copied
      in
      release b (y.ty,src);
      result
  | Literal [] -> "zeroinitializer"
  | Literal elements ->
      (* A chain of insertvalue operations forces LLVM to repeatedly
         materialize a growing aggregate at -O0. Verified constant fields
         can be placed directly, since they have no observable evaluation.
         For dynamic fields preserve lexical order, including calls/panics. *)
      let is_constant (_, item) = match item.op with Const _ -> true | _ -> false in
      if List.for_all is_constant elements then (
        let n, elem = array_type expr.ty in
        let items = Array.make n (llvm_type elem ^ " zeroinitializer") in
        List.iter (fun (index, value) ->
          items.(index) <- typed (elem, expression b value)
        ) elements;
        "[" ^ String.concat ", " (Array.to_list items) ^ "]")
      else (
        let base = spill b expr.ty "zeroinitializer" in
        List.iter (fun (index, value) ->
          let item = expression b value in
          let addr = element_address b expr.ty base (string_of_int index) in
          instr b "store %s %s, ptr %s" (llvm_type value.ty) item addr
        ) elements;
        temp b "load %s, ptr %s" (llvm_type expr.ty) base)
  | Load v ->
      let value = load b v in
      retain b v.ty value;
      value
  | Unary (op, x) ->
      let operand = expression b x in
      let t = llvm_type x.ty in
      (match op with
       | "+" | "min" | "max" -> operand
       | "-" when floating x.ty -> temp b "fneg %s %s" t operand
       | "-" -> temp b "sub %s 0, %s" t operand
       | "!" | "^" -> temp b "xor %s %s, -1" t operand
       | _ -> invalid_arg ("invalid unary operation " ^ op))
  | Binary (("&&" | "||") as op, x, y) ->
      let lhs = expression b x in
      let from = b.current and right = fresh b "rhs" and join = fresh b "join" in
      if op = "&&" then branch b lhs right join else branch b lhs join right;
      start b right;
      let rhs = expression b y in
      let last = b.current in
      jump b join;
      start b join;
      temp b "phi i1 [ %s, %%%s ], [ %s, %%%s ]" lhs from rhs last
  | Binary (op, x, y) ->
      let lhs = expression b x in
      let rhs = expression b y in
      (match x.ty with
       | Array _ -> compare_arrays b op x.ty lhs rhs
       | Struct fields -> compare_structs b op x.ty fields lhs rhs
       | Handle _ ->
           let result = temp b "icmp %s i64 %s, %s" (predicate false op) lhs rhs in
           release b (x.ty,lhs);
           release b (y.ty,rhs);
           result
       | SliceTy _ ->
           let p = owner b x.ty lhs and q = owner b y.ty rhs in
           let result = temp b "icmp %s ptr %s, %s" (predicate false op) p q in
           release b (x.ty,lhs);
           release b (y.ty,rhs);
           result
       | _ -> binary b op x.ty lhs y.ty rhs)
  | Convert x ->
      let value = expression b x in
      (match x.ty, expr.ty with
       | Handle _, Handle _ -> value
       | src, dst when src = dst -> value
       | src, dst when floating src && floating dst ->
           let op = if src = Float32 then "fpext" else "fptrunc" in
           temp b "%s %s %s to %s" op (llvm_type src) value (llvm_type dst)
       | src, dst when integer src && floating dst ->
           let op = if signed src then "sitofp" else "uitofp" in
           temp b "%s %s %s to %s" op (llvm_type src) value (llvm_type dst)
       | src, dst when floating src && integer dst -> float_to_int b src dst value
       | String, SliceTy (Uint8 | Int32) ->
           let dst = scratch b expr.ty in
           let ptr = data b value and len = length b value in
           instr b "call void @gc_to_slice(ptr %s, ptr %s, i64 %s, i64 %d)"
             dst ptr len (element_size expr.ty);
           release b (x.ty,value);
           temp b "load %%slice, ptr %s" dst
       | SliceTy (Uint8 | Int32), String ->
           let size = scratch b Int64 in
           let ptr = slice_address b x.ty value "0" and len = slice_len b value in
           let bytes = temp b "call ptr @gc_from_slice(ptr %s, i64 %s, i64 %d, ptr %s)"
             ptr len (element_size x.ty) size in
           release b (x.ty,value);
           make_string b bytes (temp b "load i64, ptr %s" size)
       | _, String ->
           temp b "call %%str @from_rune(i64 %s)" (cast_int b x.ty Uint64 value)
       | _ -> cast_int b x.ty expr.ty value)
  | (Len ({ty=SliceTy _;_} as x) | Cap x) as op ->
      let value = expression b x in
      let n = match op with Cap _ -> capacity b value | _ -> slice_len b value in
      release b (x.ty,value);
      n
  | Index (({ty=SliceTy elem;_} as x), n) ->
      let value, finish = slice_access b x (scalar_leaf n) in
      let addr = checked_slice_address b x.ty value (evaluate_index b n) in
      let item = temp b "load %s, ptr %s" (llvm_type elem) addr in
      finish ();
      item
  | Len ({ty=Array (n,_);_} as x) ->
      ignore (expression b x);
      string_of_int n
  | Index (({ty=Array (_,elem);_} as x), n) ->
      let base = match x.op with
        | Load v -> address b v
        | _ -> spill b x.ty (expression b x)
      in
      let addr = checked_address b x.ty base (evaluate_index b n) in
      temp b "load %s, ptr %s" (llvm_type elem) addr
  | Len x ->
      let value = expression b x in
      let len = length b value in
      release b (String, value);
      len
  | Slice (x, low, high) ->
      let str = expression b x in
      let size = length b str in
      let bound fallback = function
        | None -> fallback, 0
        | Some e -> cast_int b e.ty Uint64 (expression b e), Bool.to_int (signed e.ty)
      in
      let lo, signed_lo = bound "0" low in
      let hi, signed_hi = bound size high in
      let ptr = temp b "call ptr @gc_slice(ptr %s, i64 %s, i64 %s, i64 %s, i32 %d, i32 %d)"
        (data b str) size lo hi signed_lo signed_hi in
      release b (String, str);
      make_string b ptr (temp b "sub i64 %s, %s" hi lo)
  | (Index (x, n) | Decode (x, n) | DecodeWidth (x, n)) as op ->
      let str = expression b x in
      let index = cast_int b n.ty Uint64 (expression b n) in
      let size = length b str in
      let outside = temp b "icmp uge i64 %s, %s" index size in
      panic_if b outside "@gc_bounds(i64 %s, i64 %s, i32 %d)"
        index size (Bool.to_int (signed n.ty));
      let ptr = temp b "getelementptr i8, ptr %s, i64 %s" (data b str) index in
      let value = match op with
        | Index _ -> temp b "load i8, ptr %s" ptr
        | _ ->
            let remain = temp b "sub i64 %s, %s" size index in
            let width_only = match op with DecodeWidth _ -> 1 | _ -> 0 in
            let decoded = temp b "call i64 @gc_decode(ptr %s, i64 %s, i32 %d)"
              ptr remain width_only in
            cast_int b Uint64 expr.ty decoded
      in
      release b (String, str);
      value
  | Call (name, args) ->
      let actuals = arguments b args in
      temp b "call %s %s(%s)" (llvm_type expr.ty) (symbol name) actuals
  | Before (temps, name, args, body) ->
      let tys = List.map (fun (v : var) -> v.ty) temps in
      let results = values b (Multi (name, args, tys)) in
      assign b (List.map Option.some temps) results;
      expression b body
(* The local slot keeps the backing alive for this single access. Borrow
   only when every intervening evaluation is a scalar leaf, and no earlier
   store in the same assignment can rebind the owner. All other accesses
   keep a separate reference, including views, calls and global loads. *)
and slice_access b x stable =
  match x.op with
  | Load v when b.optimize && stable && not v.global -> load b v, Fun.id
  | _ ->
      let value = expression b x in
      value, (fun () -> release b (x.ty,value))
(* Capture pointer operands before evaluating the right side. Delay
   the actual store (and a possible nil panic) until assignment phase two. *)
and prepare_place b e =
  match e.op with
  | Load v ->
      let ptr = address b v in
      (fun () -> ptr)
  | Deref x ->
      let ptr = expression b x in
      (fun () -> checked_pointer b ptr)
  | Field (base,i) ->
      let parent = prepare_place b base in
      (fun () -> field_address b base.ty (parent ()) i)
  | _ -> invalid_arg "not an addressable place"
and evaluate_index b e =
  cast_int b e.ty Uint64 (expression b e), Bool.to_int (signed e.ty)
and arguments b exprs =
  String.concat ", " (List.map (fun e -> typed (e.ty, expression b e)) exprs)
and values b = function
  | Values exprs -> List.map (fun e -> e.ty, expression b e) exprs
  | Multi (name, args, tys) ->
      let actuals = arguments b args in
      let ty = result_type tys in
      let call = sprintf "call %s %s(%s)" ty (symbol name) actuals in
      match tys with
      | [] -> instr b "%s" call; []
      | [t] -> [t, temp b "%s" call]
      | _ ->
          let aggregate = temp b "%s" call in
          List.mapi (fun i t -> t, temp b "extractvalue %s %s, %d" ty aggregate i) tys

let output b printer args =
  (* Evaluate the entire argument list before any output, including nested
     calls which may themselves print or panic. *)
  let vs = values b (Values args) in
  let stream = match printer with Print | Println -> 1 | FmtPrint | FmtPrintln -> 0 in
  let newline = printer = Println || printer = FmtPrintln in
  let char c = instr b "call void @gc_print_char(i32 %d, i32 %d)" stream (Char.code c) in
  let rec print_value ?(top=false) ty value =
    match ty with
    | Pointer _ | NamedPtr _ ->
        let raw () = instr b "call void @gc_print_pointer(i32 %d, ptr %s)" stream value in
        (* fmt expands a non-nil pointer to a struct only at top level.
           Pointers nested in the struct print addresses, even for cycles. *)
        (match pointee b.layouts ty with
         | Struct _ as t when top && stream=0 ->
             let empty = fresh b "nil" and full = fresh b "nonnull" and done_ = fresh b "done" in
             branch b (temp b "icmp eq ptr %s, null" value) empty full;
             start b empty;
             raw (); jump b done_;
             start b full;
             char '&';
             let x = temp b "load %s, ptr %s" (llvm_type t) value in
             retain b t x;
             print_value t x; jump b done_;
             start b done_
         | _ -> raw ())
    | Struct fields ->
        char '{';
        List.iteri (fun i (_,member_ty) ->
          if i > 0 then char ' ';
          (* print_value consumes each owned field separately. *)
          print_value member_ty (field b ty value i)) fields;
        char '}'
    | Array _ | SliceTy _ ->
        let elem, count, read = match ty with
          | Array (n,elem) ->
              let base = spill b ty value in
              elem, string_of_int n, element b ty base
          | _ ->
              let elem = slice_element ty in
              elem, slice_len b value, (fun i ->
                let addr = slice_address b ty value i in
                temp b "load %s, ptr %s" (llvm_type elem) addr)
        in
        char '[';
        indexed_loop b count (fun i ->
          let between = fresh b "space" and item = fresh b "item" in
          branch b (temp b "icmp ne i64 %s, 0" i) between item;
          start b between;
          char ' ';
          jump b item;
          start b item;
          print_value elem (read i));
        char ']';
        release b (ty,value)
    | String ->
        let ptr = data b value and len = length b value in
        instr b "call void @gc_print_string(i32 %d, ptr %s, i64 %s)" stream ptr len;
        instr b "call void @gc_release(ptr %s)" ptr
    | Bool ->
        let arg = temp b "zext i1 %s to i32" value in
        instr b "call void @gc_print_bool(i32 %d, i32 %s)" stream arg
    | Handle _ | Float32 | Float64 -> invalid_arg "unsupported builtin output"
    | _ ->
        let printer = if signed ty then "int" else "uint" in
        instr b "call void @gc_print_%s(i32 %d, i64 %s)"
          printer stream (cast_int b ty Int64 value)
  in
  let rec write prev = function
    | [] -> ()
    | (ty, value) :: rest ->
        if prev <> None && (newline || (printer = FmtPrint && prev <> Some String && ty <> String))
        then char ' ';
        print_value ~top:true ty value;
        write (Some ty) rest
  in
  write None vs;
  if newline then char '\n';
  instr b "call void @gc_flush(i32 %d)" stream

let return b slots vs =
  List.iter (release_storage b) slots;
  match vs with
  | [] -> finish b "ret void"
  | [v] -> finish b "ret %s" (typed v)
  | _ ->
      let ty = result_type (List.map fst vs) in
      let _, result = List.fold_left (fun (i, aggregate) v ->
        i + 1, temp b "insertvalue %s %s, %s, %d" ty aggregate (typed v) i
      ) (0, "poison") vs in
      finish b "ret %s %s" ty result

(* The standard library bridge uses five uint64 words per slot. Passing
   descriptors by address keeps C aggregate calling conventions out of LLVM.
   Only pointer-free integer and boolean elements can cross by reference. *)
let bridge_tag =
  let scalar = function
    | Int -> 1 | Uint -> 2 | Int8 -> 3 | Uint8 -> 4 | Int16 -> 5 | Uint16 -> 6
    | Int32 -> 7 | Uint32 -> 8 | Int64 -> 9 | Uint64 -> 10 | Uintptr -> 11 | Bool -> 12
    | _ -> invalid_arg "unsupported standard library bridge element" in
  function
  | String -> 13 | Float32 -> 14 | Float64 -> 15 | Handle _ -> 16
  | SliceTy elem -> 100 + scalar elem
  | Array (_,elem) -> 200 + scalar elem
  | t -> scalar t

let bridge_word b buffer i =
  temp b "getelementptr i64, ptr %s, i64 %d" buffer i

let bridge_buffer b count =
  if count = 0 then "null" else
  let ty = Array (5 * count, Uint64) in
  let buffer = scratch b ty in
  instr b "store %s zeroinitializer, ptr %s" (llvm_type ty) buffer;
  buffer

let bridge_slot b buffer index ty =
  let base = bridge_word b buffer (index * 5) in
  instr b "store i64 %d, ptr %s" (bridge_tag ty) base;
  let write field word =
    let ptr = bridge_word b base field in
    instr b "store i64 %s, ptr %s" word ptr in
  (match ty with
   | Array (n,_) -> write 2 (string_of_int n); write 3 (string_of_int n)
   | _ -> ());
  base, write

let bridge_argument b args i (v : var) =
  let _, write = bridge_slot b args i v.ty in
  let pointer field ptr = write field (temp b "ptrtoint ptr %s to i64" ptr) in
  match v.ty with
  | Array _ -> pointer 1 (address b v)
  | _ ->
      let value = load b v in
      match v.ty with
      | String ->
          let n = length b value in
          pointer 1 (data b value);
          write 2 n; write 3 n
      | SliceTy _ ->
          pointer 1 (slice_address b v.ty value "0");
          write 2 (slice_len b value);
          write 3 (capacity b value);
          pointer 4 (owner b v.ty value)
      | Float32 ->
          let bits = temp b "bitcast float %s to i32" value in
          write 1 (cast_int b Uint32 Uint64 bits)
      | Float64 -> write 1 (temp b "bitcast double %s to i64" value)
      | Bool -> write 1 (temp b "zext i1 %s to i64" value)
      | Handle _ -> write 1 value
      | _ -> write 1 (cast_int b v.ty Uint64 value)

let bridge b fn slots key =
  let argc = List.length fn.params and resultc = List.length fn.results in
  let args = bridge_buffer b argc and results = bridge_buffer b resultc in
  List.iteri (bridge_argument b args) fn.params;
  let destinations = List.mapi (fun i ty ->
    let ptr, _ = bridge_slot b results i ty in
    ptr, ty) fn.results in
  let keyptr = data b (literal b key) in
  instr b "call void @gocaml_call(ptr %s, i64 %d, ptr %s, i64 %d, ptr %s, i64 %d)"
    keyptr (String.length key) args argc results resultc;
  (* The runtime must retain any aliases of incoming slices before return
     drops the parameter slots. Returned handles already own one reference. *)
  let values = List.map (fun (ptr, ty) ->
    let n = match ty with Array (n,_) -> n | _ -> 0 in
    let dst = scratch b ty in
    let unpin = match ty with SliceTy _ -> "@gocaml_unpin" | _ -> "null" in
    instr b "call void @gocaml_import(ptr %s, ptr %s, i64 %d, i64 %d, ptr %s, i64 %d, ptr %s)"
      dst ptr (bridge_tag ty) n args argc unpin;
    ty, temp b "load %s, ptr %s" (llvm_type ty) dst) destinations in
  return b slots values

(* IR depths count every loop and switch. A switch occupies a frame even
   when a continue jumps through it to a loop's post block. *)
type branch_target = { break_to : string; continue_to : string option }

let branch_target targets depth =
  match List.nth_opt targets depth with
  | Some target -> target
  | None -> invalid_arg "branch target outside enclosing statements"

let rec statements b slots targets stmts =
  let statement = function
    | Bridge _ -> invalid_arg "standard library bridge must be a complete function body"
    | Fresh v ->
        if escaped b v then (
          let value = load b v in
          retain b v.ty value;
          initialize_storage b v;
          store b v value)
        else if boxed b v then (
          let _, elem = array_type v.ty in
          instr b "call void @gc_fresh(ptr %s, i64 %d)" (slot v) (element_size (SliceTy elem)))
    | Assign (targets, rhs) ->
        (* Phase one evaluates indices and RHS expressions from left to right.
           In phase two, each store checks its bounds at its own turn. *)
        let prepare = function
          | None -> release b
          | Some (Slot v) -> fun (_, value) -> drop_slot b v; store b v value
          | Some (Place x) ->
              let place = prepare_place b x in
              fun ((t,_) as value) ->
                let addr = place () in
                if managed t then release b (t,temp b "load %s, ptr %s" (llvm_type t) addr);
                instr b "store %s, ptr %s" (typed value) addr
          | Some (SliceElement (x,index)) ->
              let stable = match targets,rhs with
                | [_],Values [y] -> scalar_leaf index && scalar_leaf y
                | _ -> false in
              let slice, finish = slice_access b x stable in
              let i = evaluate_index b index in
              fun value ->
                let address = checked_slice_address b x.ty slice i in
                instr b "store %s, ptr %s" (typed value) address;
                finish ()
          | Some (Element (v, index)) ->
              let i = evaluate_index b index in
              fun value ->
                let address = checked_address b v.ty (address b v) i in
                instr b "store %s, ptr %s" (typed value) address
        in
        let writers = List.map prepare targets in
        let vs = values b rhs in
        List.iter2 (fun write v -> write v) writers vs
    | Clear x ->
        let value = expression b x in
        let ptr = slice_address b x.ty value "0" and len = slice_len b value in
        instr b "call void @gc_clear(ptr %s, i64 %s, i64 %d)" ptr len (element_size x.ty);
        release b (x.ty,value)
    | PlaceUpdate (x,op,rhs) ->
        let place = prepare_place b x in
        let y = expression b rhs in
        let addr = place () in
        let t = llvm_type x.ty in
        let old = temp b "load %s, ptr %s" t addr in
        let value = binary b op x.ty old rhs.ty y in
        instr b "store %s %s, ptr %s" t value addr
    | SliceUpdate (base, index, op, rhs) ->
        let slice, finish = slice_access b base (scalar_leaf index && scalar_leaf rhs) in
        let i = evaluate_index b index in
        let y = expression b rhs in
        let addr = checked_slice_address b base.ty slice i in
        let elem = slice_element base.ty in
        let x = temp b "load %s, ptr %s" (llvm_type elem) addr in
        let updated = binary b op elem x rhs.ty y in
        instr b "store %s %s, ptr %s" (llvm_type elem) updated addr;
        finish ()
    | Update (v, index, op, rhs) ->
        let i = evaluate_index b index in
        let y = expression b rhs in
        let addr = checked_address b v.ty (address b v) i in
        let _, elem = array_type v.ty in
        let x = temp b "load %s, ptr %s" (llvm_type elem) addr in
        let updated = binary b op elem x rhs.ty y in
        instr b "store %s %s, ptr %s" (llvm_type elem) updated addr
    | Set (destinations, rhs) ->
        let vs = values b rhs in
        assign b destinations vs
    | Invoke (name, args, tys) -> List.iter (release b) (values b (Multi (name, args, tys)))
    | Output (printer, args) -> output b printer args
    | Panic (name, x) ->
        let prefix, suffix = match name with
          | None -> "panic: ", "\n"
          | Some t when x.ty = String -> "panic: " ^ t ^ "(\"", "\")\n"
          | Some t -> "panic: " ^ t ^ "(", ")\n"
        in
        let bytes s = {ty=String; op=Const (Bytes s)} in
        (* Output evaluates all inputs before emitting any bytes. This matters
           for nested calls and for an argument that itself panics. *)
        output b Print [bytes prefix; x; bytes suffix];
        (* No return edge follows a terminal panic. Release this frame's
           owned values after the payload has been evaluated and printed. *)
        List.iter (release_storage b) slots;
        instr b "call void @gc_panic_exit()";
        finish b "unreachable"
    | If (test, yes, no) ->
        let cond = expression b test in
        let left = fresh b "then" and right = fresh b "else" and join = fresh b "end" in
        branch b cond left right;
        start b left;
        statements b slots targets yes;
        let left_closed = b.closed in
        fallthrough b join;
        start b right;
        statements b slots targets no;
        let right_closed = b.closed in
        fallthrough b join;
        if not (left_closed && right_closed) then start b join
    | Loop (test, body, post) ->
        let check = fresh b "test" and run = fresh b "body" in
        let step = fresh b "step" and past = fresh b "exit" in
        jump b check;
        start b check;
        (match test with
         | Some cond -> branch b (expression b cond) run past
         | None -> jump b run);
        start b run;
        let frame label = { break_to = past; continue_to = Some label } :: targets in
        statements b slots (frame step) body;
        fallthrough b step;
        start b step;
        statements b slots (frame check) post;
        fallthrough b check;
        start b past
    | Switch cases ->
        let past = fresh b "end_switch" in
        let arms = List.map (fun arm -> fresh b "case", arm) cases in
        let default = List.find_map (function
          | label, (None, _, _) -> Some label
          | _ -> None) arms in
        (* Dispatch in lexical order, skipping default until all tests fail.
           A fallthrough jumps straight to the next body without its test. *)
        List.iter (function
          | _, (None, _, _) -> ()
          | label, (Some test, _, _) ->
              let next = fresh b "check" in
              branch b (expression b test) label next;
              start b next
        ) arms;
        jump b (Option.value ~default:past default);
        let rec bodies = function
          | [] -> ()
          | (label, (_, body, fall)) :: rest ->
              start b label;
              statements b slots ({ break_to = past; continue_to = None } :: targets) body;
              let next = match fall, rest with
                | false, _ -> past
                | true, (next, _) :: _ -> next
                | true, [] -> invalid_arg "fallthrough in last case"
              in
              fallthrough b next;
              bodies rest
        in
        bodies arms;
        start b past
    | Continue depth ->
        (match (branch_target targets depth).continue_to with
         | Some label -> jump b label
         | None -> invalid_arg "continue target is a switch")
    | Break depth -> jump b (branch_target targets depth).break_to
    | Return rhs -> return b slots (values b rhs)
  in
  List.iter (fun stmt -> if not b.closed then statement stmt) stmts

let emit_function b fn =
  let parameter i (v : var) = sprintf "%s %%a%d" (llvm_type v.ty) i in
  let params = String.concat ", " (List.mapi parameter fn.params) in
  Buffer.clear b.entry;
  Buffer.clear b.code;
  b.current <- "entry";
  b.closed <- false;
  let slots = fn.params @ fn.locals in
  List.iter (fun v -> instr b "%s = alloca %s" (slot v) (storage b v)) slots;
  List.iter (initialize_storage b) slots;
  List.iteri (fun i v -> store b v (sprintf "%%a%d" i)) fn.params;
  (* A return may bypass any local declaration, so cleanup must be safe
     for all slots, even those that have not executed a Set yet. *)
  List.iter (fun (v : var) -> if managed v.ty then store b v "zeroinitializer") fn.locals;
  (match fn.body with
   | [Bridge key] -> bridge b fn slots key
   | _ -> statements b slots [] fn.body);
  if not b.closed then (
    if fn.results = [] then return b slots []
    else finish b "unreachable");
  bprintf b.data "\ndefine internal %s %s(%s) {\nentry:\n"
    (result_type fn.results) (symbol fn.name) params;
  Buffer.add_buffer b.data b.entry;
  Buffer.add_buffer b.data b.code;
  Buffer.add_string b.data "}\n"

let emit ?(optimize=false) program =
  let viewed,escaped = storage_uses program in
  let b = { optimize; viewed; escaped; layouts=program.layouts;
            drops=Hashtbl.create 8; data = Buffer.create 1024; entry = Buffer.create 128; code = Buffer.create 4096;
            serial = 0; current = ""; closed = true } in
  Buffer.add_string b.data prelude;
  List.iter (fun v ->
    bprintf b.data "%s = internal global %s zeroinitializer\n" (slot v) (storage b v)
  ) program.globals;
  List.iter (emit_function b) program.funcs;
  Hashtbl.to_seq b.drops |> List.of_seq |> List.sort compare
  |> List.iter (fun (ty,name) ->
    Buffer.clear b.code;
    bprintf b.code "\ndefine internal void %s(ptr %%cell) {\n" name;
    start b "entry";
    release b (ty,temp b "load %s, ptr %%cell" (llvm_type ty));
    finish b "ret void";
    Buffer.add_string b.code "}\n";
    Buffer.add_buffer b.data b.code);
  Buffer.clear b.code;
  Buffer.add_string b.code "\ndefine i32 @main() {\n";
  start b "entry";
  if Sys.win32 then (
    let alloc, unpin =
      if needs_std program then "@gocaml_backing", "@gocaml_unpin"
      else "null", "null" in
    instr b "call void @gocaml_runtime_init(ptr %s, ptr %s)" alloc unpin);
  List.iter (initialize_storage b) program.globals;
  instr b "call void %s()" (symbol "main");
  List.iter (release_storage b) program.globals;
  finish b "ret i32 0";
  Buffer.add_string b.code "}\n";
  Buffer.add_buffer b.data b.code;
  Buffer.contents b.data
