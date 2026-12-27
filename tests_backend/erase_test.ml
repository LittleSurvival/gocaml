open Ir

let word = Defined (1, "Word", Int16)
let row = Defined (2, "Row", Array (3, word))
let text = Defined (3, "Text", String)
let more_text = Defined (4, "MoreText", text)

(* Construct the expected machine program independently of Erase.program.
   Identity conversions must preserve calls and the multi-value binding. *)
let example named =
  let word, row, text, other =
    if named then word, row, text, more_text
    else Int16, Array (3, Int16), String, String in
  let global = { id=1; ty=row; global=true } in
  let arg = { id=2; ty=text; global=false } in
  let count = { id=3; ty=word; global=false } in
  let message = { id=4; ty=other; global=false } in
  let index = { ty=Int; op=Const (Number Z.zero) } in
  let number = { ty=word; op=Const (Number Z.one) } in
  let str = { ty=text; op=Const (Bytes "abc") } in
  let read (v : var) = {ty=v.ty; op=Load v} in
  let convert ty x = if named then {ty; op=Convert x} else x in
  let pair = {
    name="pair"; params=[arg]; results=[word;other]; locals=[];
    body=[Return (Values [number;convert other (read arg)])]
  } in
  let pre = Before ([count;message],"pair",[str],read count) in
  let main = {
    name="main"; params=[]; results=[]; locals=[count;message];
    body=[
      Set ([Some global], Values [{ ty=row; op=Literal [0,number] }]);
      Assign ([Some (Element (global,index)); Some (Slot message)],
              Multi ("pair",[str],[word;other]));
      Update (global,index,"+",number);
      Output (Println,[{ty=word;op=pre}; convert text (read message)]);
      Output (Println,[{ty=word;op=Index (read global,index)}]);
      Invoke ("pair",[str],[word;other]);
    ]
  } in
  {layouts=[]; globals=[global]; funcs=[main;pair]}

let reject p =
  match Llvm.emit p with
  | exception Invalid_argument _ -> ()
  | _ -> failwith "LLVM accepted a program with unerased named types"

let invalid_ir x =
  let main = {name="main"; params=[]; results=[]; locals=[];
              body=[Set ([None],Values [x])]} in
  match Verify.check {layouts=[]; globals=[];funcs=[main]} with
  | exception Failure msg when String.starts_with ~prefix:"invalid IR:" msg -> ()
  | _ -> failwith "accepted invalid machine operation"

let compile body =
  let source = Printf.sprintf {|package main
type X int
type R [2]X
type T [2]int
type S string
type Flag bool
func main() { %s }
|} body in
  let file = Parser.parse "named.go" source in
  Sema.compile ~executable:true [file]

let () =
  assert (underlying row = Array (3,word));
  assert (representation row = Array (3,Int16));
  assert (representation (Struct ["x",word; "s",more_text]) =
          Struct ["x",Int16; "s",String]);
  assert (representation (Defined (5,"List",SliceTy word)) = SliceTy Int16);
  assert (integer word && signed word && width word = 16);
  assert (not (integer row || integer more_text));
  let p = example true in
  assert (not (needs_std p));
  let foreign = { name="foreign"; params=[]; results=[]; locals=[];
                  body=[Bridge "P:bytes"] } in
  assert (needs_std {layouts=[]; globals=[]; funcs=[foreign]});
  assert (needs_std {layouts=[]; globals=[{id=0; ty=Handle "error"; global=true}]; funcs=[]});
  let no_error = { foreign with results=[Handle "error"];
    body=[Return (Values [{ty=Handle "error"; op=Nil}])] } in
  assert (needs_std {layouts=[]; globals=[]; funcs=[no_error]});
  let machine = Erase.program p in
  assert (machine = example false);
  assert (Erase.program machine = machine);
  Verify.check machine;
  ignore (Llvm.emit machine);
  reject p;
  let bare_expression = {ty=word; op=Const (Number Z.zero)} in
  let main = {name="main"; params=[]; results=[]; locals=[];
              body=[Output (Println,[bare_expression])]} in
  reject {layouts=[]; globals=[];funcs=[main]};
  (* Dynamic element access and field offsets rely on the verifier to
     reject malformed layouts before emitting any raw memory operations. *)
  let byte = {ty=Uint8; op=Const (Number Z.one)} in
  let record = {ty=Struct ["_",Uint8; "s",String]; op=Literal []} in
  let bytes = {ty=SliceTy Uint8; op=Nil} in
  let ints = {ty=SliceTy Int64; op=Nil} in
  List.iter invalid_ir [
    {ty=Pointer Int; op=Address byte};
    {ty=Pointer Int; op=Allocate byte};
    {ty=Uint8; op=Deref {ty=Pointer Int;op=Nil}};
    {ty=NamedPtr (99,"Missing");op=Nil};
    {ty=Uint8; op=Field (record,0)};
    {ty=String; op=Field (record,2)};
    {ty=Array (1,Uint8); op=Literal [1,byte]};
    {ty=Array (1,record.ty); op=Literal [0,record]};
    {ty=Array (1,Struct ["x",Handle "bytes.Buffer"]); op=Literal []};
    {ty=SliceTy (Struct ["x",Uint8]); op=Nil};
    {ty=SliceTy Uint8; op=Literal [-1,byte]};
    {ty=Int; op=Copy (bytes,ints)};
    {ty=SliceTy Int64; op=AppendSlice (ints,bytes)};
  ];
  (* These types have equal machine representations. Source checking has
     to finish before erasure or each invalid statement would appear valid. *)
  List.iter (fun body ->
    match compile body with
    | exception Diagnostic.Error _ -> ()
    | _ -> failwith ("invalid source accepted: " ^ body))
    ["v := R(T{1,2}); println(v[0])";
     "s := S(\"abc\"); var x string = s[1:]; print(x)";
     "var x X; var y int = x; print(y)";
     "var x X; { type X int; var y X = x; print(y) }"];
  let valid = compile
    "var r R; var x [2]X = r; var f Flag = r == x; if f { print(x[0]) }" in
  Verify.check (Erase.program valid)

let () =
  let lower body =
    let source = Printf.sprintf {|package main
var global = []int{1}
func f() int { return 0 }
func main() { %s }
|} body in
    let file = Parser.parse "ownership.go" source in
    let program = Erase.program (Sema.compile ~executable:true [file]) in
    Verify.check program;
    let count op optimize =
      let prefix = "call void @gc_" ^ op ^ "(" in
      Llvm.emit ~optimize program |> String.split_on_char '\n'
      |> List.filter (fun s -> String.starts_with ~prefix (String.trim s))
      |> List.length in
    (* Count matched changes before LLVM's standard optimization pipeline.
       The bounds check must remain for every access, even in borrowed mode. *)
    let saved op = count op false - count op true in
    assert (count "bounds" false > 0 && saved "bounds" = 0);
    assert (saved "retain" = saved "release");
    saved "retain" in
  assert (lower "a:=[]int{2}; i:=0; a[i]=i; a[0]++; println(a[i])" = 3);
  List.iter (fun body -> assert (lower body = 0)) [
    "println(global[0])";
    "a:=[]int{2}; a,a[0]=nil,4";
    "a:=[]int{2}; a[0]=f()";
    "a:=[]int{2}; a[f()]++";
    "a:=[]int{2}; println(a[f()])";
    "a:=[]int{2}; println(a[:][0])";
  ]
