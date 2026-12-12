(* Synchronous SDK callbacks use a single C convention. Handles passed to a
   native call carry one reference. Return values transfer ownership back. *)
open Diagnostic
open Scope
module T = Term
module C = Catalog

let wrapper c at sg =
  if List.length sg.inputs>3 then error at "callback has more than three inputs";
  let input ty =
    let rep = match I.underlying ty with
      | I.Handle _ -> ty
      | I.SliceTy _ as slice -> I.Handle (C.typename slice)
      | t when I.integer t -> I.Uint64
      | _ -> error at "unsupported callback parameter %s" (T.name ty) in
    let v = fresh c rep false in
    let arg = match I.underlying ty with
      | I.SliceTy _ -> T.default at (Foreign.single c at "A:" [load v] ty)
      | I.Handle _ -> load v
      | _ -> {I.ty;op=I.Convert (load v)} in
    v,arg in
  let params,args = List.split (List.map input sg.inputs) in
  let ret x = I.Return (I.Values [x]) in
  let zero = ret (T.zero I.Uint64) in
  let call ty = {I.ty;op=I.Call(sg.symbol,args)} in
  let locals = ref [] in
  let result,body = match sg.outputs with
    | [] -> I.Uint64,[I.Invoke(sg.symbol,args,[]);zero]
    | [I.Bool] -> I.Uint64,[I.If(call I.Bool,[ret (T.plain I.Uint64 (I.Number Z.one))],[zero])]
    | [I.Handle _ as ty] -> ty,[ret (call ty)]
    | [ty] when I.integer ty -> I.Uint64,[ret {I.ty=I.Uint64;op=I.Convert (call ty)}]
    | ([I.Int;I.Int] | [I.Int;I.Handle "error"]) as types ->
        let results = List.map (fun t -> fresh c t false) types in
        locals := results;
        let result = I.Handle "$results" in
        let pack = Foreign.single c at "Z+" (List.map load results) result in
        result,[I.Set(List.map Option.some results,I.Multi(sg.symbol,args,types));
                ret (T.default at pack)]
    | _ -> error at "unsupported callback result" in
  incr c.serial;
  let name = "$callback" ^ string_of_int !(c.serial) in
  c.bridges := {I.name;params;results=[result];locals= !locals;body} :: !(c.bridges);
  c.deps := Calls sg.symbol :: !(c.deps);
  {I.ty=I.Uintptr; op=I.Callback name}

(* Only synchronous callbacks, including calls to OnceValue wrappers from
   native code. Native reference counts and globals are single-threaded. *)
let synchronous key =
  List.mem key ["testing/slogtest.TestHandler";"sort.Search";"sort.Find";
                "sync.OnceFunc";"sync.OnceValue";"sync.OnceValues";
                "sort.Slice";"sort.SliceStable";"sort.SliceIsSorted"] ||
  List.exists (fun p -> String.starts_with ~prefix:p key)
    ["strings.";"bytes.";"maps.";"slices."]

let named c at key sg =
  if not (synchronous key) then error at "unsupported callback lifetime for %s" key;
  let name = Foreign.function_type (List.map C.typename sg.inputs) (List.map C.typename sg.outputs) in
  Foreign.single c at ("Q:"^name) [wrapper c at sg] (I.Handle name)

let adapt c at iface x =
  match x.T.kind with
  | I.Defined (id,_,I.SliceTy elem) as ty when id>0 && C.builtin (C.typename elem)=Some elem ->
      let method_ptr name =
        let proto = Hashtbl.find (C.get ()).methods (iface,name) in
        let inputs = ty::List.map (C.resolve at) proto.params in
        let outputs = List.map (C.resolve at) proto.results in
        match Hashtbl.find_opt c.methods (id,name) with
        | Some (lazy sg) when sg.inputs=inputs && sg.outputs=outputs -> wrapper c at sg
        | _ -> error at "%s does not implement %s (missing or incorrect %s)" (T.name ty) iface name in
      let methods = ["Len";"Less";"Swap"] @
        (if iface="container/heap.Interface" then ["Push";"Pop"] else []) in
      Foreign.single c at ("H:"^iface) (T.default at x::List.map method_ptr methods) (I.Handle iface)
  | _ -> x

let interfaces c at key args =
  match Hashtbl.find_opt (C.get ()).functions key,args with
  | Some {params=(("sort.Interface"|"container/heap.Interface") as iface)::_;_},x::rest ->
      adapt c at iface x::rest
  | _ -> args
