(* This checks the internal language, independently of opt's LLVM verifier.
   An inconsistent node is a compiler error, never a source diagnostic. *)
open Ir

let require reason ok = if not ok then failwith ("invalid IR: " ^ reason)
let var_type (v:var) = v.ty
let check (p:program) =
  let funcs = Hashtbl.create 64 and ids = Hashtbl.create 128 in
  let register global v =
    require "storage class" (v.global = global);
    require "duplicate variable" (not (Hashtbl.mem ids v.id));
    Hashtbl.add ids v.id v in
  List.iter (register true) p.globals;
  List.iter (fun f ->
    require "duplicate function" (not (Hashtbl.mem funcs f.name));
    Hashtbl.add funcs f.name (List.map var_type f.params,f.results)) p.funcs;
  let verify_function f =
    let locals = Hashtbl.create 16 in
    List.iter (fun v -> register false v; Hashtbl.add locals v.id ()) (f.params @ f.locals);
    let var v =
      require "unbound variable" (Hashtbl.find_opt ids v.id = Some v &&
                                 (v.global || Hashtbl.mem locals v.id)) in
    let rec expr e =
      let same x = require "operand type" (expr x=e.ty) in
      let int x = require "integer operand" (integer (expr x)) in
      let string x = require "string operand" (expr x=String) in
      (match e.op with
       | Const (Number n) -> require "integer literal" (integer e.ty && Term.in_range e.ty n)
       | Const (Boolean _) -> require "boolean literal" (e.ty=Bool)
       | Const (Bytes _) -> require "string literal" (e.ty=String)
       | Load v -> var v; require "load" (v.ty=e.ty)
       | Unary (op,x) ->
           same x;
           require "unary" (if op="!" then e.ty=Bool else integer e.ty && List.mem op ["+";"-";"^"])
       | Binary (op,x,y) ->
           let a = expr x and b = expr y in
           require "binary" (match op with
             | "<<" | ">>" -> integer a && integer b && e.ty=a
             | "&&" | "||" -> a=Bool && b=Bool && e.ty=Bool
             | "==" | "!=" -> a=b && e.ty=Bool
             | "<" | ">" | "<=" | ">=" -> a=b && a<>Bool && e.ty=Bool
             | "+" | "min" | "max" -> a=b && a=e.ty && a<>Bool
             | "-" | "*" | "/" | "%" | "|" | "&" | "^" | "&^" -> integer a && a=b && a=e.ty
             | _ -> false)
       | Convert x ->
           let a = expr x in
           require "conversion" (a=e.ty || integer a && (integer e.ty || e.ty=String))
       | Len x -> string x; require "length" (e.ty=Int)
       | Index (x,i) -> string x; int i; require "index" (e.ty=Uint8)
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
    let rec block loop breakable = List.iter (function
      | Set (vs,values) ->
          let ts = rhs values in
          require "assignment arity" (List.length vs = List.length ts);
          List.iter2 (fun v ty -> Option.iter (fun v ->
            var v; require "store" (v.ty=ty)) v) vs ts
      | Invoke (name,args,ts) -> call name args ts
      | Output (_,xs) -> List.iter (fun e -> ignore (expr e)) xs
      | If (cond,yes,no) -> test cond; block loop breakable yes; block loop breakable no
      | Loop (cond,body,post) -> Option.iter test cond; block true true body; block true true post
      | Switch arms ->
          let default = ref false and n = List.length arms in
          List.iteri (fun i (cond,body,fall) ->
            (match cond with
             | Some x -> test x
             | None -> require "duplicate default" (not !default); default := true);
            require "fallthrough" (not fall || i+1<n);
            block loop true body) arms
      | Break -> require "break" breakable
      | Continue -> require "continue" loop
      | Return values -> require "return" (rhs values=f.results)) in
    block false false f.body in
  List.iter verify_function p.funcs
