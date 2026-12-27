type loc = Diagnostic.loc
type 'a node = { at : loc; it : 'a }
type ident = string node
type typ =
  | Named of ident
  | Qualified of ident * ident
  | Array of expr * typ
  | Pointer of loc * typ
  | SliceType of typ
  | Map of loc * typ * typ
  | Struct of loc * (ident list * typ) list
and expr = expr_kind node
and expr_kind =
  | Int of Z.t
  | Float of string
  | Rune of int
  | String of string
  | Name of string
  | Unary of string * expr
  | Binary of string * expr * expr
  | Call of expr * expr list
  | Selector of expr * ident
  | Index of expr * expr
  | Slice of expr * expr option * expr option
  | FullSlice of expr * expr option * expr * expr
  | ArrayLit of expr option * typ * (expr option * expr) list
  | SliceLit of typ * (expr option * expr) list
  | TypeExpr of typ
  | Spread of expr
  | NamedLit of ident * (expr option * expr) list
  | StructLit of typ * (expr option * expr) list
  | MapLit of typ * (expr option * expr) list
  | ElidedLit of (expr option * expr) list
  | FuncLit of func
  | Paren of expr

and alias = ident * bool * typ (* true for = aliases, false for defined types *)

and binding = {
  names : ident list;
  annotation : typ option;
  values : expr list;
  iota : int option; (* Some for a const spec including a repeated initializer *)
}
and stmt = stmt_kind node
and stmt_kind =
  | Decl of binding list
  | TypeAlias of alias list
  | Assign of expr list * string * expr list (* includes := and op= *)
  | Inc of expr * string (* ++ or -- *)
  | Expr of expr
  | Block of stmt list
  | If of stmt option * expr * stmt list * stmt list
  | Switch of stmt option * expr option * (expr list option * stmt list) list
  | Fallthrough
  | For of stmt option * expr option * stmt option * stmt list
  | Range of expr list * string * expr * stmt list
  | Return of expr list
  | Label of ident * stmt
  | Break of ident option
  | Continue of ident option
  | Empty

and param = ident option * typ
and func = {
  name : ident;
  receiver : param option;
  params : param list;
  results : param list;
  body : stmt list;
}
type file = {
  package : ident;
  imports : (ident option * string node) list;
  aliases : alias list;
  globals : binding list;
  funcs : func list;
}
