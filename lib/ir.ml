type typ = Int | Uint | Int8 | Uint8 | Int16 | Uint16 | Int32 | Uint32 | Int64 | Uint64 | Uintptr | Bool | String
  | Array of int * typ
  | Defined of int * string * typ

let rec underlying = function Defined (_,_,ty) -> underlying ty | ty -> ty

let rec representation ty = match underlying ty with
  | Array (n,elem) -> Array (n,representation elem)
  | t -> t

let width ty = match underlying ty with
  | Int8 | Uint8 -> 8 | Int16 | Uint16 -> 16 | Int32 | Uint32 -> 32
  | Int | Uint | Int64 | Uint64 | Uintptr -> 64
  | Defined _ -> assert false
  | Bool | String | Array _ -> invalid_arg "non-integer width"
let signed ty = match underlying ty with Int | Int8 | Int16 | Int32 | Int64 -> true | _ -> false
let integer ty = match underlying ty with
  | Int | Uint | Int8 | Uint8 | Int16 | Uint16 | Int32 | Uint32 | Int64 | Uint64 | Uintptr -> true
  | _ -> false

type var = { id : int; ty : typ; global : bool }
type value = Number of Z.t | Boolean of bool | Bytes of string
type expr = { ty : typ; op : operation }
and operation =
  | Const of value
  | Load of var
  | Literal of (int * expr) list (* sparse array initializer in source order *)
  | Unary of string * expr
  | Binary of string * expr * expr
  | Convert of expr
  | Len of expr
  | Index of expr * expr
  | Slice of expr * expr option * expr option (* byte bounds, upper exclusive *)
  | Decode of expr * expr (* UTF-8 rune at byte offset in string *)
  | DecodeWidth of expr * expr (* corresponding byte length, 1 on invalid UTF-8 *)
  | Call of string * expr list (* exactly one result *)
  | Before of var list * string * expr list * expr (* bind multiple results before evaluating expression *)
type rhs = Values of expr list | Multi of string * expr list * typ list
type printer = Print | Println | FmtPrint | FmtPrintln
type target = Slot of var | Element of var * expr
type stmt =
  | Assign of target option list * rhs (* evaluate indices and RHS before stores *)
  | Update of var * expr * string * expr (* array[index] op= rhs, op omits '=' *)
  | Set of var option list * rhs (* None discards, all evaluated before stores *)
  | Invoke of string * expr list * typ list (* discard results *)
  | Output of printer * expr list
  | Panic of string option * expr (* optional qualified display name survives erasure *)
  | If of expr * stmt list * stmt list
  | Loop of expr option * stmt list * stmt list (* test, body, post *)
  | Switch of (expr option * stmt list * bool) list (* test or default, body, fallthrough *)
  | Break
  | Continue
  | Return of rhs
type func = {
  name : string;
  params : var list;
  results : typ list;
  locals : var list; (* excludes params; initialized by explicit Set *)
  body : stmt list;
}
type program = { globals : var list; funcs : func list }
