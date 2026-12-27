(* This checks the internal language, independently of opt's LLVM verifier.
   An inconsistent node is a compiler error, never a source diagnostic. *)
open Ir

let require reason ok = if not ok then failwith ("invalid IR: " ^ reason)
let var_type (v:var) = v.ty
let ordered t = Term.numeric t || t=String
let array = function
  | Array (size,ty) when size>=0 && size<=4096 && Term.array_element ty -> size,ty
  | _ -> failwith "invalid IR: array type"
let slice = function
  | SliceTy ty when integer ty || ty=Bool -> ty
  | _ -> failwith "invalid IR: slice type"
let element = function SliceTy _ as t -> slice t | t -> snd (array t)
let copyable dst src =
  let t = slice dst in
  if src=String then t=Uint8 else t=slice src
let field_type ?(blank=false) ty i =
  match ty with
  | Struct fields when i>=0 && i<List.length fields ->
      let id,t = List.nth fields i in
      require "blank field access" (blank || id<>"_"); t
  | _ -> failwith "invalid IR: struct field"
let check (p:program) =
  let target t =
    require "expected pointer" (is_pointer t);
    let ty = try pointee p.layouts t with Not_found ->
      failwith "invalid IR: missing pointer target" in
    require "invalid pointer target" (cell_type ty);
    ty in
  let rec validate ty =
    require "defined type after erasure" (ty=representation ty);
    match ty with
    | Array _ | SliceTy _ -> ignore (element ty)
    | Pointer t -> ignore (target ty); validate t
    | NamedPtr _ -> ignore (target ty)
    | Struct fields -> List.iter (fun (_,t) ->
        require "field type" (cell_type t); validate t) fields
    | _ -> () in
  let seen = Hashtbl.create 16 in
  List.iter (fun (id,t) ->
    require "duplicate layout" (not (Hashtbl.mem seen id));
    require "invalid layout" (cell_type t);
    Hashtbl.add seen id (); validate t) p.layouts;
  let funcs = Hashtbl.create 64 and ids = Hashtbl.create 128 in
  let register global v =
    require "storage class" (v.global = global);
    validate v.ty;
    require "duplicate variable" (not (Hashtbl.mem ids v.id));
    Hashtbl.add ids v.id v in
  List.iter (register true) p.globals;
  List.iter (fun f ->
    List.iter validate f.results;
    require "duplicate function" (not (Hashtbl.mem funcs f.name));
    Hashtbl.add funcs f.name (List.map var_type f.params,f.results)) p.funcs;
  let verify_function f =
    let locals = Hashtbl.create 16 in
    List.iter (fun v -> register false v; Hashtbl.add locals v.id ()) (f.params @ f.locals);
    let var v =
      require "unbound variable" (Hashtbl.find_opt ids v.id = Some v &&
                                 (v.global || Hashtbl.mem locals v.id)) in
    let rec expr e =
      validate e.ty;
      let same x = require "operand type" (expr x=e.ty) in
      let int x = require "integer operand" (integer (expr x)) in
      let string x = require "string operand" (expr x=String) in
      (match e.op with
       | Callback name ->
           let scalar = function Handle _ | Int | Uint | Int64 | Uint64 | Uintptr -> true | _ -> false in
           require "scalar callback signature" (e.ty=Uintptr &&
             match Hashtbl.find_opt funcs name with
             | Some (args,[result]) -> List.length args<=3 && List.for_all scalar (result::args)
             | _ -> false)
       | Const (Number n) -> require "integer literal" (integer e.ty && Term.in_range e.ty n)
       | Const (Float n) -> require "float literal" (Term.floating e.ty && Float.is_finite n)
       | Const (Boolean _) -> require "boolean literal" (e.ty=Bool)
       | Const (Bytes _) -> require "string literal" (e.ty=String)
       | Load v -> var v; require "load" (v.ty=e.ty)
       | Field (x,i) -> require "field read" (e.ty=field_type (expr x) i)
       | Nil -> (match e.ty with Handle _ | NamedPtr _ | Pointer _ -> () | _ -> ignore (slice e.ty))
       | Address x ->
           require "address" (addressable x && expr x = target e.ty)
       | Allocate x -> require "allocation" (expr x = target e.ty)
       | Deref x -> require "dereference" (target (expr x) = e.ty)
       | Make (n,m) -> ignore (slice e.ty); int n; Option.iter int m
       | Cap x -> ignore (slice (expr x)); require "capacity" (e.ty=Int)
       | View (x,lo,hi,m) ->
           let elem = slice e.ty in
           (match expr x,x.op with
            | Array (_,t),Load _ -> require "array view" (t=elem)
            | t,_ -> require "slice view" (t=e.ty));
           List.iter (Option.iter int) [lo;hi;m];
           require "full slice needs high bound" (m=None || hi<>None)
       | Append (x,xs) ->
           same x;
           let t = slice e.ty in
           List.iter (fun value -> require "append" (expr value=t)) xs
       | AppendSlice (x,y) ->
           same x; require "append slice" (copyable e.ty (expr y))
       | Copy (x,y) -> require "copy" (e.ty=Int && copyable (expr x) (expr y))
       | Literal items ->
           let expected i = match e.ty with
             | Struct _ as t -> field_type ~blank:true t i
             | ty ->
                 let n,t = match ty with SliceTy t -> 4096,t | _ -> array ty in
                 require "literal index" (i>=0 && i<n); t in
           let seen = Hashtbl.create 8 in
           List.iter (fun (index,value) ->
             require "element" (expr value=expected index && not (Hashtbl.mem seen index));
             Hashtbl.add seen index ()) items
       | Unary (op,x) ->
           same x;
           require "unary" (match op with
             | "!" -> e.ty=Bool
             | "min" | "max" -> ordered e.ty
             | "+" | "-" -> Term.numeric e.ty
             | _ -> integer e.ty && op="^")
       | Binary (op,x,y) ->
           let a = expr x and b = expr y in
           require "binary" (match op with
             | "<<" | ">>" -> integer a && integer b && e.ty=a
             | "&&" | "||" -> a=Bool && b=Bool && e.ty=Bool
             | "==" | "!=" -> a=b && e.ty=Bool &&
                 (match a with SliceTy _ | Handle _ -> x.op=Nil || y.op=Nil | _ -> true)
             | "<" | ">" | "<=" | ">=" -> a=b && ordered a && e.ty=Bool
             | "+" | "min" | "max" -> a=b && a=e.ty && ordered a
             | "-" | "*" | "/" -> Term.numeric a && a=b && a=e.ty
             | "%" | "|" | "&" | "^" | "&^" -> integer a && a=b && a=e.ty
             | _ -> false)
       | Convert x ->
           let a = expr x in
           require "conversion" (a=e.ty || Term.text_conversion a e.ty ||
                                 (match a,e.ty with Handle _,Handle _ -> true | _ -> false) ||
                                 Term.numeric a && Term.numeric e.ty || integer a && e.ty=String)
       | Len x ->
           let t = expr x in
           if t<>String then ignore (element t);
           require "length" (e.ty=Int)
       | Index (x,i) ->
           let t = expr x in
           int i;
           require "index" (e.ty=(if t=String then Uint8 else element t))
       | Slice (x,a,b) -> string x; Option.iter int a; Option.iter int b;
           require "substring" (e.ty=String)
       | Decode (x,i) | DecodeWidth (x,i) ->
           string x; require "rune offset" (expr i=Int);
           require "decode" (e.ty=(match e.op with Decode _ -> Int32 | _ -> Int))
       | Call (name,args) -> call name args [e.ty]
       | Before (vs,name,args,after) ->
           List.iter var vs;
           call name args (List.map var_type vs); same after);
      e.ty
    and call name args results =
      let signature = List.map expr args,results in
      require ("call " ^ name) (Hashtbl.find_opt funcs name=Some signature) in
    let rhs = function
      | Values xs -> List.map expr xs
      | Multi (name,args,ts) -> call name args ts; ts in
    let test x = require "condition" (expr x=Bool) in
    let check_element v i =
      var v;
      require "index type" (integer (expr i));
      snd (array v.ty) in
    let check_slice base i =
      require "slice index type" (integer (expr i));
      slice (expr base) in
    let update t op y =
      let b = expr y in
      require "element update" (integer t &&
        (if op="<<" || op=">>" then integer b
         else t=b && List.mem op ["+";"-";"*";"/";"%";"&";"|";"^";"&^"])) in
    let rec block controls = List.iter (function
      | Bridge key ->
          require "library bridge body" (f.body=[Bridge key] && f.locals=[] &&
            String.starts_with ~prefix:"$std" f.name &&
            List.length (String.split_on_char '\t' key)=1+List.length f.params);
          List.iter (function
            | Struct _ | UntypedNil | Defined _ | Pointer _ | NamedPtr _ -> require "bridge type" false
            | _ -> ()) (List.map var_type f.params @ f.results)
      | Fresh v -> var v; require "fresh global" (not v.global)
      | Assign (targets,values) ->
          let ts = rhs values in
          require "assignment arity" (List.length targets = List.length ts);
          List.iter2 (fun dst ty -> match dst with
            | None -> ()
            | Some (Slot v) -> var v; require "assign" (ty=v.ty)
            | Some (Place x) -> require "indirect store" (addressable x && expr x=ty)
            | Some (SliceElement (x,i)) -> require "slice element store" (check_slice x i=ty)
            | Some (Element (v,i)) -> require "element store" (check_element v i=ty)) targets ts
      | PlaceUpdate (x,op,y) ->
          require "addressable update" (addressable x);
          let ty = expr x in
          if ty=String then require "string update" (op="+" && expr y=String)
          else update ty op y
      | Update (v,i,op,y) -> update (check_element v i) op y
      | SliceUpdate (x,i,op,y) -> update (check_slice x i) op y
      | Clear x -> ignore (slice (expr x))
      | Set (vs,values) ->
          let ts = rhs values in
          require "assignment arity" (List.length vs = List.length ts);
          List.iter2 (fun v ty -> Option.iter (fun v ->
            var v; require "store" (v.ty=ty)) v) vs ts
      | Invoke (name,args,ts) -> call name args ts
      | Output (_,xs) -> List.iter (fun e -> match expr e with
          | Handle _ | Float32 | Float64 -> require "native print type" false | _ -> ()) xs
      | Panic (_,x) ->
          let t = expr x in
          require "panic payload" (integer t || t=String || t=Bool)
      | If (cond,yes,no) -> test cond; block controls yes; block controls no
      | Loop (cond,body,post) ->
          Option.iter test cond; block (`Loop::controls) body; block (`Loop::controls) post
      | Switch arms ->
          let default = ref false and n = List.length arms in
          List.iteri (fun i (cond,body,fall) ->
            (match cond with
             | Some x -> test x
             | None -> require "duplicate default" (not !default); default := true);
            require "fallthrough" (not fall || i+1<n);
            block (`Switch::controls) body) arms
      | Break n -> require "break" (n >= 0 && List.nth_opt controls n <> None)
      | Continue n -> require "continue" (n >= 0 && List.nth_opt controls n = Some `Loop)
      | Return values -> require "return" (rhs values=f.results)) in
    block [] f.body in
  List.iter verify_function p.funcs
