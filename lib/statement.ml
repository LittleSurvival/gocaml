open Ast
open Diagnostic
open Scope
open Expression

let scoped c f =
  let child = nested c in
  let result = f child in
  check_used (current child); result

(* An array whose elements can escape through a slice must have a fresh
   identity on every execution of its declaration. LLVM lowering only
   allocates backing storage for variables that are actually sliced. *)
let fresh_arrays vars =
  List.filter_map (fun (v:I.var) -> match I.underlying v.ty with
    | I.Array _ -> Some (I.Fresh v)
    | _ -> None) vars

let declare c (b:Ast.binding) =
  let scope = current c in
  match b.iota with
  | Some _ ->
      arity (List.hd b.names).at (List.length b.names) (List.length b.values);
      let ts = List.map (const_value c b) b.values in
      List.iter2 (fun id t -> define scope id (lazy (Constant t))) b.names ts; []
  | None ->
      let types,values = init_values c b in
      let vars = List.map2 (fun id ty ->
        if id.it = "_" then None else
        let v = local c ty in
        define ~check_use:true scope id (lazy (Variable v)); Some v) b.names types in
      fresh_arrays (List.filter_map Fun.id vars) @ [I.Set(vars,values)]

let destination ?(read=false) c e =
  match (strip e).it with
  | Selector (base,id) when Foreign.selector c base<>None ->
      let path = Option.get (Foreign.selector c base) in
      (match source_member c path id with
       | Some (Variable v) -> Some (I.Slot v,v.ty)
       | _ -> error id.at "cannot assign to package selector %s" id.it)
  | Selector (base,id) ->
      let v = Option.get (target ~read:true c base) in
      let i,ty = field id v.ty in
      Some (I.FieldSlot(v,i),ty)
  | Index (base,index) ->
      let indexed = T.index e.at (expression c base) (expression c index) in
      (match indexed.form with
       | T.Runtime {op=I.Index(x,i);ty} ->
           (match I.underlying x.ty, x.op with
            | I.Array _,I.Load v -> Some (I.Element(v,i),ty)
            | I.SliceTy _,_ -> Some (I.SliceElement(x,i),ty)
            | _ -> error e.at "cannot assign to indexed value")
       | _ -> assert false)
  | _ -> Option.map (fun v -> I.Slot v,v.I.ty) (target ~read c e)

let assign c at left short values =
  let ts = kinds values in
  arity at (List.length left) (List.length ts);
  let added = ref [] in
  let names = Hashtbl.create 8 in
  let lhs e ty =
    if not short then destination c e else
    let id = identifier e in
    if id.it = "_" then None else (
      if Hashtbl.mem names id.it then error id.at "%s repeated in :=" id.it;
      Hashtbl.add names id.it ();
      if Hashtbl.mem (current c) id.it then destination c e else
      let v = local c ty in
      added := v :: !added;
      define ~check_use:true (current c) id (lazy (Variable v)); Some (I.Slot v,ty)) in
  let vars = List.map2 lhs left ts in
  if short && !added=[] then error at "no new variables on left of :=";
  let types = List.map2 (fun v ty -> match v with Some (_,t) -> t | None -> ty) vars ts in
  fresh_arrays (List.rev !added) @ [I.Assign(List.map (Option.map fst) vars,coerce c at types values)]

let update c e op rhs =
  let operand x index ty =
    let lhs = {I.ty; op=I.Index(x,index)} in
    let value = T.binary e.at op (T.runtime lhs) rhs in
    match (T.assign e.at ty value).op with
    | I.Binary(_,_,y) -> y
    | _ -> assert false in
  match Option.get (destination ~read:true c e) with
  | I.Slot v,ty ->
      let value = T.binary e.at op (Term.runtime (load v)) rhs in
      I.Set([Some v],I.Values [T.assign e.at ty value])
  | (I.FieldSlot(v,i) as dst),ty ->
      let lhs = T.runtime {I.ty;op=I.Field(load v,i)} in
      let result = T.binary e.at op lhs rhs in
      I.Assign([Some dst],I.Values [T.assign e.at ty result])
  | I.Element(v,index),ty ->
      I.Update(v,index,op,operand (load v) index ty)
  | I.SliceElement(x,index),ty -> I.SliceUpdate(x,index,op,operand x index ty)

let set var value = I.Set([Some var],I.Values [value])
let condition c e =
  let t = expression c e in
  if I.underlying t.kind<>I.Bool then error e.at "non-boolean condition";
  T.default e.at t
let clean_end body =
  let rec drop = function {it=Empty;_}::xs -> drop xs | xs -> xs in
  drop (List.rev body)

(* Count every intervening loop/switch. A continue skips switches when
   selecting its destination but still crosses them in the IR. *)
let branch c at is_continue label =
  let rec find depth = function
    | [] ->
        (match label with
         | Some id -> error id.at "invalid %s label %s"
             (if is_continue then "continue" else "break") id.it
         | None -> error at "%s" (if is_continue then "continue outside loop"
                                   else "break outside loop or switch"))
    | target::rest ->
        let matches = match label with
          | Some id -> target.label = Some id.it
          | None -> true in
        if matches && (not is_continue || target.loop) then (
          Option.iter (fun id -> Hashtbl.find c.labels id.it := true) label;
          if is_continue then I.Continue depth
          else (Hashtbl.replace c.breaks target.start (); I.Break depth))
        else find (depth+1) rest in
  find 0 c.controls

let rec terminates c body =
  let terminates = terminates c in
  match clean_end body with
  | [] -> false
  | s::_ ->
      match s.it with
      | Return _ | Fallthrough -> true
      | Label (_,stmt) -> terminates [stmt]
      | Expr e -> Hashtbl.mem c.panics e.at
      | Block b -> terminates b
      | If (_,_,a,b) -> terminates a && terminates b
      | For (_,None,_,_) -> not (Hashtbl.mem c.breaks s.at)
      | Switch (_,_,arms) ->
          List.exists (fun (e,_) -> e=None) arms &&
          not (Hashtbl.mem c.breaks s.at) && List.for_all (fun (_,body) -> terminates body) arms
      | _ -> false

let rec statements c xs = List.concat_map (statement c) xs
and block c xs = scoped c (fun c -> statements c xs)
and optional c = function None -> [] | Some s -> statement c s
and statement ?label c s =
  let at = s.at in
  let enter loop = {c with controls={label;start=at;loop} :: c.controls} in
  match s.it with
  | Empty -> []
  | Label ({it="_";_},stmt) -> statement c stmt
  | Label (id,stmt) ->
      if Hashtbl.mem c.labels id.it then error id.at "label %s already defined" id.it;
      let used = ref false in
      Hashtbl.add c.labels id.it used;
      let body = statement ~label:id.it c stmt in
      if not !used then error id.at "label %s declared and not used" id.it;
      body
  | Block body -> block c body
  | Decl bs -> List.concat_map (declare c) bs
  | TypeAlias aliases ->
      List.iter (fun a -> ignore (Lazy.force (alias c (current c) a))) aliases; []
  | Expr e -> [invoke c e]
  | Assign ([lhs],":=",[{it=FuncLit fn;_}]) ->
      let id = identifier lhs in
      if id.it="_" then error at "no new variables in short declaration";
      let sg = c.literal c fn in
      define ~check_use:true (current c) id (lazy (Function sg)); []
  | Inc (e,op) -> [update c e (if op="++" then "+" else "-") (Term.num Z.one)]
  | Assign ([{it=Index (base,index);_} as lhs],"=",[rhs]) ->
      let x = expression c base in
      (match Catalog.collection x.kind with
       | None -> assign c at [lhs] false (group c [rhs])
       | Some collection ->
           let _,idx,elem = Foreign.index index.at collection (expression c index) in
           let value = Foreign.argument rhs.at elem (expression c rhs) in
           [Foreign.effect_call c at "W:" [T.default at x;idx;value]])
  | Assign (left,("="|":=" as op),right) ->
      assign c at left (op=":=") (group ~count:(List.length left) c right)
  | Assign ([lhs],op,[rhs]) ->
      [update c lhs (String.sub op 0 (String.length op - 1)) (expression c rhs)]
  | Assign _ -> error at "invalid compound assignment"
  | Return [] when c.named <> [] ->
      let read (id,v) =
        if id.it <> "_" then (
          match resolve c at id.it with
          | Some (Variable w) when w.id=v.I.id -> ()
          | _ -> error at "result parameter %s is shadowed" id.it);
        load v in
      [I.Return (I.Values (List.map read c.named))]
  | Return es -> [I.Return (coerce c at c.results (group c es))]
  | If (init,cond,yes,no) -> scoped c (fun c ->
      let setup = optional c init in
      let test = condition c cond in
      setup @ [I.If(test,block c yes,block c no)])
  | For (init,cond,post,body) -> scoped (enter true) (fun c ->
      let setup = optional c init in
      let test = Option.map (condition c) cond in
      (* Since Go 1.22, the next variable is created before post, including
         a continue edge. It initially holds the previous iteration's value. *)
      let rebind = List.filter (function I.Fresh _ -> true | _ -> false) setup in
      let step = rebind @ optional c post in
      setup @ [I.Loop(test,block c body,step)])
  | Range (left,op,e,body) -> scoped (enter true) (fun c -> range c at left op e body)
  | Switch (init,tag,arms) -> scoped (enter false) (fun c -> switch c at init tag arms)
  | Fallthrough -> error at "fallthrough out of place"
  | Break id -> [branch c at false id]
  | Continue id -> [branch c at true id]

and range c at left op e body =
  let limit = expression c e in
  let string = I.underlying limit.kind = I.String in
  let array = match I.underlying limit.kind with I.Array (_,t) -> Some t | _ -> None in
  let slice = T.slice_type limit.kind in
  let external_elem = match Catalog.collection limit.kind with
    | Some (Catalog.Slice elem) -> Some (Catalog.resolve at elem)
    | _ -> None in
  let indexed = string || slice || array<>None || external_elem<>None in
  if not (indexed || I.integer limit.kind) then error at "cannot range over %s" (T.name limit.kind);
  let ty = match left,op with
    | [dst],"=" when limit.untyped && not indexed ->
        (match destination c dst with None -> limit.kind | Some (_,t) -> t)
    | _ -> limit.kind in
  let bound = local c ty in
  let source = T.assign at ty limit in
  let counter = local c (if indexed then I.Int else ty) in
  let i = load counter and x = load bound in
  let omit = match left with
    | [] | [_] | [_;{it=Name "_";_}] -> array<>None && not (T.contains_call source)
    | _ -> false in
  let init = if omit then [] else [set bound source] in
  let last = match I.underlying ty with
    | I.Array(n,_) -> T.plain I.Int (I.Number (Z.of_int n))
    | I.String | I.SliceTy _ -> {I.ty=I.Int; op=I.Len x}
    | I.Handle _ -> T.default at (Foreign.single c at "L:" [x] I.Int)
    | _ -> x in
  let test = {I.ty=I.Bool; op=I.Binary("<",i,last)} in
  let step = if string then {I.ty=I.Int; op=I.DecodeWidth(x,i)}
             else T.plain counter.ty (I.Number Z.one) in
  let next = set counter {I.ty=counter.ty; op=I.Binary("+",i,step)} in
  let values = match left with
    | [] -> []
    | [_] -> [i]
    | [_;_] when array<>None ->
        let ty = Option.get array in
        [i; if omit then T.zero ty else {I.ty; op=I.Index(x,i)}]
    | [_;_] when string -> [i; {I.ty=I.Int32; op=I.Decode(x,i)}]
    | [_;_] when slice -> [i; {I.ty=T.element_type at ty; op=I.Index(x,i)}]
    | [_;_] when external_elem<>None ->
        [i; T.default at (Foreign.single c at "I:" [x;i] (Option.get external_elem))]
    | _ -> error at "too many range variables" in
  let prefix = if left=[] then [] else
    assign c at left (op=":=") (Singles (List.map T.runtime values)) in
  let body = block c body in
  init @ [set counter (T.zero counter.ty); I.Loop(Some test,prefix @ body,[next])]

and switch c at init tag arms =
  let setup = optional c init in
  let tag = match tag with
    | None -> T.plain I.Bool (I.Boolean true)
    | Some e -> T.default e.at (expression c e) in
  let slot = local c tag.ty in
  let constants = Hashtbl.create 16 in
  let equal e =
    let candidate = expression c e in
    if T.slice_type tag.ty && candidate.kind<>I.UntypedNil then
      error e.at "slice may only be compared to nil";
    let value = T.assign e.at tag.ty candidate in
    (match value.op with
     | I.Const v when I.underlying tag.ty <> I.Bool ->
         if Hashtbl.mem constants v then error e.at "duplicate case";
         Hashtbl.add constants v ()
     | _ -> ());
    {I.ty=I.Bool; op=I.Binary("==",load slot,value)} in
  let cases = function
    | [] -> error at "empty case"
    | e::es -> List.fold_left (fun a b ->
        {I.ty=I.Bool; op=I.Binary("||",a,equal b)}) (equal e) es in
  let last = List.length arms - 1 in
  let arm i (es,body) =
    let test = Option.map cases es in
    let falls,body = match clean_end body with
      | {it=Fallthrough;at}::xs ->
          if i=last then error at "cannot fallthrough final case";
          true,List.rev xs
      | _ -> false,body in
    test,block c body,falls in
  setup @ [set slot tag; I.Switch (List.mapi arm arms)]
