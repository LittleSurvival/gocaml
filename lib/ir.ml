type typ = Int | Uint | Int8 | Uint8 | Int16 | Uint16 | Int32 | Uint32 | Int64 | Uint64 | Uintptr | Bool | String
  | Handle of string | Float32 | Float64
  | Array of int * typ
  | SliceTy of typ
  | Struct of (string * typ) list
  (* Stop recursive expansion at pointers to named types. Their id,
     unlike the display name, is unique across packages and scopes. *)
  | NamedPtr of int * string
  | Pointer of typ
  | UntypedNil
  | Defined of int * string * typ

let rec underlying = function Defined (_,_,ty) -> underlying ty | ty -> ty

let pointer = function
  | Defined (id,name,_) -> NamedPtr (id,name)
  | t -> Pointer t

let is_pointer t = match underlying t with Pointer _ | NamedPtr _ -> true | _ -> false

let pointee layouts t = match underlying t with
  | Pointer elem -> elem
  | NamedPtr (id,_) -> List.assoc id layouts
  | _ -> invalid_arg "not a native pointer"

let rec representation ty = match underlying ty with
  | Pointer elem -> Pointer (representation elem)
  | Array (n,elem) -> Array (n,representation elem)
  | SliceTy elem -> SliceTy (representation elem)
  | Struct fields -> Struct (List.map (fun (name,t) -> name,representation t) fields)
  | UntypedNil -> invalid_arg "untyped nil reached type erasure"
  | t -> t

let width ty = match underlying ty with
  | Int8 | Uint8 -> 8 | Int16 | Uint16 -> 16 | Int32 | Uint32 -> 32
  | Float32 -> 32
  | Int | Uint | Int64 | Uint64 | Uintptr | Float64 | Handle _ -> 64
  | Defined _ -> assert false
  | Bool | String | Array _ | SliceTy _ | Struct _ | Pointer _ | NamedPtr _ | UntypedNil -> invalid_arg "non-integer width"
let signed ty = match underlying ty with Int | Int8 | Int16 | Int32 | Int64 -> true | _ -> false
let integer ty = match underlying ty with
  | Int | Uint | Int8 | Uint8 | Int16 | Uint16 | Int32 | Uint32 | Int64 | Uint64 | Uintptr -> true
  | _ -> false

let cell_type t = integer t || is_pointer t ||
  match underlying t with Bool | String | Struct _ -> true | _ -> false

type var = { id : int; ty : typ; global : bool }
type value = Number of Z.t | Boolean of bool | Bytes of string | Float of float
type expr = { ty : typ; op : operation }
and operation =
  | Const of value
  | Callback of string (* address of a compiled, non-capturing function *)
  | Nil (* typed pointer, slice or handle nil at the erasure boundary *)
  | Address of expr (* addressable variable, field path or dereference *)
  | Deref of expr
  | Allocate of expr (* fresh cell, initialized from its argument *)
  | Make of expr * expr option
  | Cap of expr
  | View of expr * expr option * expr option * expr option
  | Append of expr * expr list
  | AppendSlice of expr * expr
  | Copy of expr * expr
  | Load of var
  | Literal of (int * expr) list (* sparse aggregate initializer in source order *)
  | Unary of string * expr
  | Binary of string * expr * expr
  | Convert of expr
  | Len of expr
  | Index of expr * expr
  | Field of expr * int
  | Slice of expr * expr option * expr option (* byte bounds, upper exclusive *)
  | Decode of expr * expr (* UTF-8 rune at byte offset in string *)
  | DecodeWidth of expr * expr (* corresponding byte length, 1 on invalid UTF-8 *)
  | Call of string * expr list (* exactly one result *)
  | Before of var list * string * expr list * expr (* bind multiple results before evaluating expression *)

let rec addressable e = match e.op with
  | Load _ | Deref _ -> true
  | Field (x,_) -> addressable x
  | _ -> false

type rhs = Values of expr list | Multi of string * expr list * typ list
type printer = Print | Println | FmtPrint | FmtPrintln
type target =
  | Slot of var
  | Element of var * expr
  | SliceElement of expr * expr
  | Place of expr (* dereference or addressable field *)
type stmt =
  | Bridge of string (* complete body of a synthetic external wrapper *)
  | Fresh of var (* rebind observable storage, preserving its current value *)
  | PlaceUpdate of expr * string * expr
  | SliceUpdate of expr * expr * string * expr
  | Clear of expr
  | Assign of target option list * rhs (* evaluate indices and RHS before stores *)
  | Update of var * expr * string * expr (* array[index] op= rhs, op omits '=' *)
  | Set of var option list * rhs (* None discards, all evaluated before stores *)
  | Invoke of string * expr list * typ list (* discard results *)
  | Output of printer * expr list
  | Panic of string option * expr (* optional qualified display name survives erasure *)
  | If of expr * stmt list * stmt list
  | Loop of expr option * stmt list * stmt list (* test, body, post *)
  | Switch of (expr option * stmt list * bool) list (* test or default, body, fallthrough *)
  | Break of int (* zero-based depth counting all enclosing loops and switches *)
  | Continue of int (* same depth convention, but the target must be a loop *)
  | Return of rhs
type func = {
  name : string;
  params : var list;
  results : typ list;
  locals : var list; (* excludes params; initialized by explicit Set *)
  body : stmt list;
}
type program = { globals : var list; funcs : func list; layouts : (int * typ) list }

(* The runtime hooks in the module entry and the linker must agree. *)
let needs_std (program : program) =
  let is_handle = function Handle _ -> true | _ -> false in
  let handle (v : var) = is_handle v.ty in
  List.exists handle program.globals || List.exists (fun f ->
    List.exists handle f.params || List.exists is_handle f.results || List.exists handle f.locals ||
    match f.body with [Bridge _] -> true | _ -> false) program.funcs
