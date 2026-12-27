(* Keep this fixture independent of the parser, the stdlib symbol inventory
   and the Go toolchain. The C endpoint checks the exact five-word ABI. *)
open Ir

let serial = ref 0
let local ty = incr serial; { id = !serial; ty; global = false }
let read (v : var) = {ty=v.ty; op=Load v}
let number ty i = {ty; op=Const (Number (Z.of_int i))}
let int i = number Int i
let real ty x = {ty; op=Const (Float x)}
let str s = {ty=String; op=Const (Bytes s)}
let boolean v = {ty=Bool; op=Const (Boolean v)}
let nil ty = {ty; op=Nil}
let convert ty x = {ty; op=Convert x}
let compare op x y = {ty=Bool; op=Binary(op,x,y)}
let arithmetic op x y = {ty=x.ty; op=Binary(op,x,y)}
let index ty x i = {ty; op=Index(x,int i)}
let line args = Output (Println,args)
let set v x = Set ([Some v],Values [x])
let invoke name args = Invoke(name,args,[])
let wrapper name types results =
  {name; params=List.map local types; locals=[]; results; body=[Bridge name]}

let handle = Handle "test.Object"
let words = SliceTy Int16
let bytes = Array (3,Uint8)
let flags = SliceTy Bool
let x = local words
let h = local handle
let text = local String
let sub = local words
let copied = local words
let empty = local flags
let absent = local flags
let external_a = local words
let external_b = local words
let arr = local bytes
let f = local Float32
let d = local Float64
let returned = [h;text;sub;copied;empty;absent;arr;f;d]
let result_types = List.map (fun (v : var) -> v.ty) returned
let params =
  [int (-1); number Uint 2; number Int8 (-3); number Uint8 4;
   number Int16 (-5); number Uint16 6; number Int32 (-7); number Uint32 8;
   number Int64 (-9); number Uint64 10; number Uintptr 11; boolean true;
   str "a\000b"; real Float32 1.25; real Float64 (-2.5); nil handle;
   {ty=words; op=View(read x,Some(int 1),Some(int 3),None)};
   {ty=bytes; op=Literal [0,number Uint8 42;2,number Uint8 255]};
   {ty=flags; op=Literal [0,boolean true]}; nil flags]

let conversions v =
  [Int8;Uint8;Int16;Uint16;Int32;Uint32;Int64;Uint64]
  |> List.map (fun ty -> convert ty v) |> line

(* All externally invoked callbacks use a uniform uint64 ABI. The first
   callback returns one owned handle obtained by a nested bridge call. *)
let callback name = {ty=Uintptr;op=Callback name}
let factory = {name="factory"; params=[]; locals=[]; results=[handle];
               body=[Return(Values [{ty=handle;op=Call ("acquire",[])}])]}
let weighted =
  let a = local Uint64 and b = local Uint64 and c = local Uint64 in
  let value = arithmetic "+" (arithmetic "*" (read a) (read b)) (read c) in
  {name="權重$3"; params=[a;b;c]; locals=[]; results=[Uint64];
   body=[Return(Values [value])]}

let floats a b =
  let zero = arithmetic "-" a a in
  let nan = arithmetic "/" zero zero in
  let infinity = arithmetic "/" a zero in
  [line [compare "!=" nan nan; compare "==" nan nan; compare ">=" nan a;
         compare ">" infinity a; compare "<=" b a; compare "<" b a];
   line [convert Int (arithmetic "+" a b); convert Int (arithmetic "-" a b);
         convert Int (arithmetic "*" a b); convert Int (arithmetic "/" a b);
         convert Int (arithmetic "min" a b); convert Int (arithmetic "max" a b);
         convert Int {ty=a.ty; op=Unary("-",a)}];
   conversions nan; conversions infinity; conversions b]

let main = {
  name="main"; params=[]; locals=x::external_a::external_b::returned; results=[];
  body=[
    set x {ty=words; op=Literal [0,number Int16 1;1,number Int16 2;
                                  2,number Int16 3;3,number Int16 4]};
    Set (List.map Option.some returned, Multi ("exchange",params,result_types));
    line [compare "!=" (read h) (nil handle); read text; index Int16 (read x) 2;
          index Int16 (read sub) 0; index Uint8 (read arr) 1;
          compare "==" (read empty) (nil flags); compare "==" (nil flags) (read absent)];
    set x (nil words);
    SliceUpdate (read sub,int 0,"+",number Int16 2);
    line [index Int16 (read sub) 0; {ty=Int; op=Cap(read sub)};
          index Int16 {ty=words;op=View(read copied,None,Some(int 3),None)} 2];
    invoke "use" [convert (Handle "any") (read h);read sub;read f;read d];
    set h (nil handle);
    Set ([Some external_a;Some external_b],Multi ("pins",[],[words;words]));
    SliceUpdate (read external_a,int 0,"+",number Int16 2);
    line [index Int16 (read external_b) 0];
    set external_a (nil words);
    invoke "live" [read external_b];
    set external_b (nil words);
    invoke "done" [];
    invoke "callbacks" [callback factory.name;callback weighted.name];
  ] @ floats (read d) (convert Float64 (read f))
    @ floats (convert Float32 (read d)) (read f)
    @ [conversions (real Float64 0x1.8p+63);
       conversions (real Float64 0x1p+64);
       conversions (real Float64 4294967299.);
       line [convert Int (convert Float32 (int (-127)));
             convert Uint (convert Float64 (number Uint64 8193))]]
}

let () =
  let bare = {main with locals=[]; body=floats (real Float64 5.25) (real Float64 (-2.5))} in
  let funcs = if Sys.argv.(1) = "bare" then [bare] else
    [factory;weighted;wrapper "callbacks" [Uintptr;Uintptr] [];
     wrapper "acquire" [] [handle];
     wrapper "exchange" (List.map (fun x -> x.ty) params) result_types;
     wrapper "use" [Handle "any";words;Float32;Float64] [];
     wrapper "pins" [] [words;words]; wrapper "live" [words] [];
     wrapper "done" [] []; main] in
  let program = Erase.program {layouts=[]; globals=[]; funcs} in
  print_string (Llvm.emit ~optimize:(Sys.argv.(2)="O2") program)
