open Ir

let number = {ty=Int; op=Const (Number Z.one)}
let v = {id=1; ty=Int; global=false}
let program body =
  {layouts=[]; globals=[]; funcs=[{name="foo"; params=[]; results=[Int]; locals=[v]; body}]}
let rejects stmt =
  match Verify.check (program [stmt]) with
  | () -> failwith "accepted malformed IR"
  | exception Failure msg when String.starts_with ~prefix:"invalid IR:" msg -> ()

let () =
  Verify.check (program [Set([Some v],Values [number]); Return (Values [{ty=Int; op=Load v}])]);
  rejects (Break 0);
  rejects (Continue 0);
  rejects (Loop(None,[Break (-1)],[]));
  rejects (Loop(None,[Continue 1],[]));
  rejects (Loop(None,[Switch [None,[Continue 0],false]],[]));
  Verify.check (program [Loop(None,[Switch [None,[Continue 1; Break 1],false]],[])]);
  rejects (Return (Values []));
  rejects (Set([Some v], Values [Term.zero String]));
  rejects (Set([Some {v with id=7}], Values [number]));
  rejects (If(number,[],[]));
  rejects (Invoke("foo",[number],[Int]));
  rejects (Switch [None,[],true]);
  rejects (Output(Print,[{ty=Int8;op=Const (Number (Z.of_int 128))}]));
  let ptr = {ty=Pointer Int; op=Address {ty=Int; op=Load v}} in
  let dst = {ty=Int; op=Deref ptr} in
  Verify.check (program [Assign ([Some (Place dst)],Values [number]);
                         PlaceUpdate (dst,"+",number); Return (Values [dst])]);
  rejects (Output (FmtPrint,[{ptr with op=Address number}]));
  rejects (Output (FmtPrint,[{ptr with ty=Pointer Bool}]));
  rejects (Output (FmtPrint,[{ty=NamedPtr (7,"Missing"); op=Nil}]));
  rejects (Output (FmtPrint,[{ty=Pointer String; op=Allocate number}]));
  rejects (Output (FmtPrint,[{ty=Bool; op=Deref ptr}]));
  rejects (Assign ([Some (Place number)],Values [number]));
  rejects (PlaceUpdate (dst,"+",Term.zero String));
  print_endline "IR invariants passed"
