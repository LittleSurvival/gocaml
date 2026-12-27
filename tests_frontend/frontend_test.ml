open Ast

let parse = Parser.parse "test.go"

let expect_error ?pos src =
  match parse src with
  | _ -> failwith (Printf.sprintf "accepted %S" src)
  | exception Diagnostic.Error (at, msg) ->
      if msg = "" || at.file <> "test.go" || at.line < 1 || at.column < 1 ||
         (match pos with None -> false | Some p -> p <> (at.line,at.column))
      then failwith (Diagnostic.format at msg ^ " in " ^ src)

let () =
  let literal s = "package main\nfunc main(){ _ = " ^ s ^ " }" in
  let signed s = Result.is_ok (Parser.parse_all ~signed_literals:true "test.go" (literal s)) in
  List.iter (fun s -> assert (signed s))
    ["-9223372036854775808"; "9223372036854775807"; "-0x8000000000000000"];
  List.iter (fun s -> assert (not (signed s)); ignore (parse (literal s)))
    ["-9223372036854775809"; "9223372036854775808"; "0x8000000000000000";
     "1 - 9223372036854775808"]

let statements body =
  (List.hd (parse ("package p\nfunc f() {\n" ^ body ^ "\n}")).funcs).body

let () =
  let f = parse "\xef\xbb\xbfpackage 測試\r\nimport (f \"fmt\"; _ \"embed\")\n\
                 const (A int = iota+1\n B\n  C,D = 1,2)\nvar E,F int // EOF" in
  assert (f.package.it = "測試");
  assert (List.length f.imports = 2);
  (match f.globals with
   | [a; b; c; d] ->
       assert (List.map (fun x -> x.iota) [a;b;c;d] = [Some 0;Some 1;Some 2;None]);
       assert (Option.get b.annotation = Option.get a.annotation && a.values = b.values);
       assert (List.length c.names = 2 && d.values = [])
   | _ -> failwith "declaration grouping");
  expect_error "package p\nfunc 二倍(值₂ int) {}";
  let f = parse "package p\nfunc 二倍(值२, β int, b bool,) (x, y int) {return}\nfunc q(int, int) (int, bool) {}" in
  (match f.funcs with
   | [{params = [Some a,Named t; Some b,Named u; Some _,Named v]; results = [Some _,_; Some _,_]; _};
      {params = [None,_; None,_]; results = [None,_; None,_]; _}] ->
       assert (a.it="值२" && b.it="β" && t.it="int" && t=u && v.it="bool")
   | _ -> failwith "function signatures");
  let f = parse "package p\ntype T int\nfunc (v (T)) Add(x int) T { return v + T(x) }\n\
                 func ((T),) Zero() {}\nfunc (T) Value() int { return 1 }\n\
                 func (_ T) N(int, bool) {}\nfunc plain(t T) { t.Add(1) }" in
  (match f.funcs with
   | [{name={it="Add";_};receiver=Some (Some {it="v";_},Named {it="T";_});
       params=[Some {it="x";_},_];results=[None,Named {it="T";_}];_};
      {receiver=Some (None,Named {it="T";_});params=[];_};
      {receiver=Some (None,Named {it="T";_});params=[];_};
      {receiver=Some (Some {it="_";_},Named {it="T";_});params=[None,_;None,_];_};
      {receiver=None;params=[Some _,_];body=[{it=Expr {it=Call ({it=Selector _;_},[_]);_};_}];_}] -> ()
   | _ -> failwith "value receivers are independent of ordinary parameters");
  (match statements "show := func(s, sep string) {\n a,b,ok := strings.Cut(s,sep)\n fmt.Println(a,b,ok)\n}\nshow(s,t)" with
   | [{it=Assign (_,":=",[{at;it=FuncLit fn}]);_};{it=Expr {it=Call _;_};_}] ->
       assert (fn.name.at=at && at.line=3 && at.column=9 && fn.receiver=None);
       assert (List.length fn.params=2 && fn.results=[] && List.length fn.body=2)
   | _ -> failwith "function literal assigned to a local name");
  (match statements "a,b := func(x int) (q,r int) {return x/2,x%2}(7)" with
   | [{it=Assign ([_;_],":=",[{it=Call ({it=FuncLit
        {receiver=None;params=[Some _,_];results=[Some _,_;Some _,_];_};_},[_]);_}]);_}] -> ()
   | _ -> failwith "immediately invoked function literal with named results");
  (match statements "if func() bool { x:=&bytes.Buffer{}; return x!=nil }() {}" with
   | [{it=If (_, {it=Call ({it=FuncLit {body=[
       {it=Assign (_,_,[{it=Unary ("&",{it=StructLit (Qualified _,[]);_});_}]);_};_];_};_},[]);_},_,_);_}] -> ()
   | _ -> failwith "literal bodies in control headers restore composite literal parsing");
  ignore (statements "sort.Search(10, func(i int) bool { return i>=5 })");
  ignore (statements "func(){f:=func(int) int {return 0}; f(1)}()");
  let method_decl receiver = "package p\nfunc (" ^ receiver ^ ") M() {}" in
  List.iter (fun receiver -> expect_error (method_decl receiver))
    [ ""; "x,y T"; "x T,y U"; "T,U"; "x ...T"; "...T"; "x T\n"; "x T,," ];
  List.iter (fun receiver ->
    match parse (method_decl receiver) with
    | exception Diagnostic.Error (at, "pointer receivers are not supported") ->
        assert (at.line=2 && at.column=7 + String.index receiver '*')
    | _ -> failwith "expected an explicit diagnostic at the receiver pointer")
    [ "x *T"; "*T"; "(*T)"; "x ((*T))" ];
  let f = parse "package p\nvar a,b [2+3]int\nfunc f(a,b [2]int) [0]string {return [0]string{}}\nfunc g([4]int){}" in
  (match f.globals, f.funcs with
   | [{annotation=Some (Array ({it=Binary ("+",_,_);_},Named {it="int";_}));_}],
     [{params=[Some _,Array _; Some _,Array _]; results=[None,Array _];_};
      {params=[None,Array _];_}] -> ()
   | _ -> failwith "declared arrays");
  (match statements "x := [...]int{9, 2: 5, 1: 4,}; y := [1]int{1}[0]" with
   | [{it=Assign (_,_,[{it=ArrayLit (None,Named {it="int";_}, [None,_;Some _,_;Some _,_]);_}]);_};
      {it=Assign (_,_,[{it=Index ({it=ArrayLit (Some _,_,_);_},_);_}]);_}] -> ()
   | _ -> failwith "array literals and keys");
  (match statements "x := [16]T{\n0: {a,b},\n1: {c,d},\n}; y := []T{{a,b},{}}" with
   | [{it=Assign (_,_,[{it=ArrayLit (Some _,Named _,
        [Some _,{at;it=ElidedLit [None,_;None,_]}; Some _,{it=ElidedLit [_;_];_}]);_}]);_};
      {it=Assign (_,_,[{it=SliceLit (_, [None,{it=ElidedLit [_;_];_};None,{it=ElidedLit [];_}]);_}]);_}] ->
       assert (at.line=4 && at.column=4)
   | _ -> failwith "elided array and slice elements");
  (match statements "m := map[Point][]Point{{X:1}:{{2,3},{4,5}}}" with
   | [{it=Assign (_,_,[{it=MapLit (_,[Some {it=ElidedLit [Some _,_];_},
       {it=ElidedLit [None,{it=ElidedLit [_;_];_}; None,{it=ElidedLit [_;_];_}];_}]);_}]);_}] -> ()
   | _ -> failwith "elided map keys and nested values");
  List.iter (fun body -> ignore (statements body))
    ["x := [...]T{{A:1}, 4:{B:2}}"; "x := [][]T{{{1,2}}}";
     "x := map[string][]int{\"x\":{1,2,3}}"; "x := NamedArray{{x,y}}"];
  List.iter (fun expr -> expect_error ("package p\nvar x = " ^ expr))
    ["{a,b}"; "f({a,b})"; "[]T{({a,b})}"; "[]T{{a,b}.A}"; "[]T{{1}:x}";
     "struct{x T}{x:{}}"; "[]struct{x T}{{x:{}}}"; "map[K]V{{x}}";
     "[]T{{,}}"; "[2]T{1:{a,b\n}}"; "[]T{{a,b},{c:d:1}}"];
  let f = parse "package p\ntype (A = [2]int; X = int)\ntype Y = X\nvar a = A{0: 1, 2}" in
  (match f.aliases, f.globals with
   | [_,true,Array _;_,true,Named _;_,true,Named _],
     [{values=[{it=NamedLit ({it="A";_},[Some _,_;None,_]);_}];_}] -> ()
   | _ -> failwith "package aliases");
  let f = parse "package p\ntype (A [2]byte; B = A; S string)\ntype T (S)" in
  (match f.aliases with
   | [_,false,Array _;_,true,Named _;_,false,Named _;_,false,Named _] -> ()
   | _ -> failwith "defined and aliased types");
  (match statements "type (S string; T = S); var s T" with
   | [{it=TypeAlias [_,false,Named _;_,true,Named _];_}; {it=Decl [_];_}] -> ()
   | _ -> failwith "local defined type");
  (match statements "type X = A; x := X{3,5}; if x == (X{3,5}) { f(X{}) }" with
   | [{it=TypeAlias [_];_};_;{it=If _;_}] -> ()
   | _ -> failwith "local aliases");
  (match statements "甲 := 1 + 2 * 3 << 1 - 4 /*hello\nworld*/ 乙 := !x || y && z" with
   | [{it=Assign (_,":=",[{it=Binary ("-",{it=Binary ("+",_,{it=Binary ("<<",{it=Binary ("*",_,_);_},_);_});_},_);_}]);_};
      {it=Assign (_,":=",[{it=Binary ("||",{it=Unary ("!",_);_},{it=Binary ("&&",_,_);_});_}]);at;_}] ->
       assert (at.line=4 && at.column=9)
   | _ -> failwith "precedence/semicolon insertion");
  (match statements "a := 0b_1_0 + /* a */ 0o10; b := 077; c := 0X_Ff; d := 0_7" with
   | [{it=Assign (_,_,[{it=Binary ("+",{it=Int a;_},{it=Int b;_});_}]);_};
      {it=Assign (_,_,[{it=Int c;_}]);_}; {it=Assign (_,_,[{it=Int d;_}]);_};
      {it=Assign (_,_,[{it=Int e;_}]);_}] ->
       assert (List.map Z.to_int [a;b;c;d;e] = [2;8;63;255;7])
   | _ -> failwith "integer bases");
  let floats = ["1."; ".5"; "0.99"; "00_9.0"; "08e1"; "3_0.1_2E-0_2";
                "0x.8p0"; "0X_1.fp+10"; "0x1P1"; "0x1.p-1_0"] in
  List.iter (fun literal ->
    match statements ("x := " ^ literal ^ "\ny := x") with
    | [{it=Assign (_,_,[{it=Float text;_}]);_}; {it=Assign _;_}] when text=literal -> ()
    | _ -> failwith ("float spelling or semicolon: " ^ literal)) floats;
  let f = parse "package p\nimport t \"time\"\ntype D = t.Duration\nvar values []t.Time\n\
                 func f(t.Time, t.Duration) (t.Time, error) {}\nfunc g(a,b t.Time) t.Duration {}" in
  (match f.aliases,f.globals,f.funcs with
   | [_,true,Qualified ({it="t";_},{it="Duration";_})],
     [{annotation=Some (SliceType (Qualified _));_}],
     [{params=[None,Qualified _;None,Qualified _];results=[None,Qualified _;None,Named _];_};
      {params=[Some _,Qualified _;Some _,Qualified _];results=[None,Qualified _];_}] -> ()
   | _ -> failwith "qualified type names and parameter groups");
  let f = parse "package p\ntype Set map[int]bool\nvar table map[string][]string\n\
                 func f(a,b map[string]int) map[int]map[string]int {return map[int]map[string]int{0:a,1:b}}" in
  (match f.aliases,f.globals,f.funcs with
   | [_,false,Map (_,Named _,Named _)],
     [{annotation=Some (Map (_,Named _,SliceType _));_}],
     [{params=[Some _,Map _;Some _,Map _];results=[None,Map (_,_,Map _)];
       body=[{it=Return [{it=MapLit (Map _,[Some _,_;Some _,_]);_}];_}];_}] -> ()
   | _ -> failwith "map signatures, literals and nested declarations");
  (match statements "m := make(map[string]int, 4); var x map[int]string; m[\"x\"] = 2; maps.Copy(m, maps.Clone(m))" with
   | [{it=Assign (_,_,[{it=Call (_,[{it=TypeExpr (Map _);_};_]);_}]);_};
      {it=Decl [{annotation=Some (Map _);_}];_};{it=Assign ([{it=Index _;_}],_,_);_};
      {it=Expr {it=Call ({it=Selector _;_},[_;{it=Call _;_}]);_};_}] -> ()
   | _ -> failwith "make, index and library calls on maps");
  (match statements "var m map[p.Key][]q.Value; m = make(map[p.Key][]q.Value)" with
   | [{it=Decl [{annotation=Some (Map (at,Qualified (pkg,key),SliceType (Qualified (_,value))));_}];_};
      {it=Assign (_,_,[{it=Call (_,[{it=TypeExpr (Map _);_}]);_}]);_}] ->
       assert (at.line=3 && at.column=7 && pkg.it="p" && key.it="Key" && value.it="Value")
   | _ -> failwith "qualified map key/value types and make without a size");
  (match statements "m := map[string]float64{\"x\": -.5e+2, \"y\": 0xF.8p-1,}; z := m[\"x\"] + 0.25" with
   | [{it=Assign (_,_,[{it=MapLit (_,
        [Some _,{it=Unary ("-",{it=Float ".5e+2";_});_};
         Some _,{it=Float "0xF.8p-1";_}]);_}]);_};
      {it=Assign (_,_,[{it=Binary ("+",{it=Index _;_},{it=Float "0.25";_});_}]);_}] -> ()
   | _ -> failwith "map values preserve float tokens and unary signs");
  (match statements "var d time.\nDuration; d = time.Duration(1)" with
   | [{it=Decl [{annotation=Some (Qualified (_,{at;it="Duration"}));_}];_};
      {it=Assign (_,_,[{it=Call ({it=Selector _;_},_);_}]);_}] ->
       assert (at.line=4 && at.column=1)
   | _ -> failwith "qualified declaration and selector call");
  let raw = "`one\r\ntwo\r`" in
  (match statements ({|x,y,z,w := "\xFF\u00ff\377\x00\U0001F63A", '🐱', '\377', |} ^ raw) with
   | [{it=Assign (_,_,[{it=String x;_};{it=Rune y;_};{it=Rune z;_};{it=String w;_}]);_}] ->
       assert (x="\xffÿ\xff\000😺" && y=0x1f431 && z=255 && w="one\ntwo")
   | _ -> failwith "literal decoding");
  (match statements "switch x := f(); x {case 1,2: g(); fallthrough; default: case 3: h()}" with
   | [{it=Switch (Some {it=Assign (_ ,":=",_);_},Some {it=Name "x";_},
       [Some [_;_],[_;{it=Fallthrough;_}]; None,[]; Some [_],[_]]);_}] -> ()
   | _ -> failwith "expression switch");
  (match statements "switch f()\n{ case a(): break }" with
   | [{it=Switch (Some {it=Expr _;_},None,[Some [_],[{it=Break None;_}]]);_}] -> ()
   | _ -> failwith "switch semicolon insertion");
  (match statements "外:\nfor { Inner: switch {default: continue 外; break Inner} }" with
   | [{it=Label ({it="外";_}, {it=For (None,None,None,
        [{it=Label ({it="Inner";_},{it=Switch (_,_,[None,
          [{it=Continue (Some {it="外";_});_}; {it=Break (Some {it="Inner";_});_}]]);_});_}]);_});_}] -> ()
   | _ -> failwith "labeled branch destinations");
  (match statements "a: b: ; c:" with
   | [{it=Label (_, {it=Label (_, {it=Empty; at=explicit});_});_};
      {it=Label ({it="c";_}, {it=Empty; at=implicit});_}] ->
       assert (explicit.line=3 && explicit.column=7 && implicit.line=4 && implicit.column=1)
   | _ -> failwith "nested labels and implicit empty statement");
  (match statements "break\nL: continue /*\n*/ M: f()" with
   | [{it=Break None;_}; {it=Label ({it="L";_},{it=Continue None;_});_};
      {it=Label ({it="M";_},{it=Expr _;_});_}] -> ()
   | _ -> failwith "newline terminates an unlabeled branch");
  List.iter (fun body -> expect_error ("package p\nfunc f(){\n" ^ body ^ "\n}"))
    [ "(L): f()"; "a.L: return"; "1: f()"; "L\n: f()"; "L:: f()";
      "break L M"; "continue L.x"; "break (L)"; "continue 1"; "goto L"; "L: goto L";
      "if L: true {}"; "switch { case 1: L: case 2: }"; "L: else {}" ];
  let f = parse "package p\ntype P struct { x,y int\n enabled bool; _ byte }\nvar z = P{y:3,x:2}" in
  (match f.aliases, f.globals with
   | [_,false,Struct (_,[[_;_],Named _;[_],Named _;[_],Named _])],
     [{values=[{it=NamedLit (_, [Some {it=Name "y";_},_; Some {it=Name "x";_},_]);_}];_}] -> ()
   | _ -> failwith "grouped struct fields and keyed literals");
  (match statements "x := struct{A,B int}{1,2}; x.A, x.B = x.B, x.A" with
   | [{it=Assign (_,_,[{it=StructLit (Struct _, [None,_;None,_]);_}]);_};
      {it=Assign ([{it=Selector (_,a);_};{it=Selector (_,b);_}],"=",[_;_]);_}]
     when a.it="A" && b.it="B" -> ()
   | _ -> failwith "anonymous struct literal and selectors");
  let f = parse "package p\nfunc f(struct{},struct { X int }) struct{} { return struct{}{} }" in
  (match f.funcs with
   | [{params=[None,Struct (_,[]);None,Struct (_,[_])]; results=[None,Struct (_,[])];_}] -> ()
   | _ -> failwith "anonymous struct signature");
  let f = parse "package p\nvar a []int\nfunc f(x,y []byte) []byte { return append(x,y...,) }" in
  (match f.globals,f.funcs with
   | [{annotation=Some (SliceType (Named {it="int";_}));_}],
     [{params=[Some _,SliceType _;Some _,SliceType _];results=[None,SliceType _];
       body=[{it=Return [{it=Call (_,[_;{it=Spread _;_}]);_}];_}];_}] -> ()
   | _ -> failwith "slice types and variadic expansion");
  (match statements "return make([]int,2,3), []int{2: 1,3}, a[:2:3], a[1:2:3]" with
   | [{it=Return [{it=Call (_,[{it=TypeExpr (SliceType _);_};_;_]);_};
                  {it=SliceLit (_,[Some _,_; None,_]);_};
                  {it=FullSlice (_,None,_,_);_};{it=FullSlice (_,Some _,_,_);_}];_}] -> ()
   | _ -> failwith "slice composite literals and full slices");
  (match statements "if a := []int{1,2}; a != nil { f(a[0:1:2]...) }" with
   | [{it=If (Some {it=Assign (_,":=",[{it=SliceLit (_,[_;_]);_}]);_},
              {it=Binary ("!=",_,{it=Name "nil";_});_},
              [{it=Expr {it=Call (_,[{it=Spread {it=FullSlice _;_};_}]);_};_}],[]);_}] -> ()
   | _ -> failwith "literal in if init and variadic slice expansion");
  (match statements "return make(T,3), append(x, y...), ([]byte)(s)" with
   | [{it=Return [{it=Call ({it=Name "make";_},[{it=Name "T";_};_]);_};
                  {it=Call ({it=Name "append";_},[_;{it=Spread _;_}]);_};
                  {it=Call ({it=Paren {it=TypeExpr (SliceType _);_};_},[_]);_}];_}] -> ()
   | _ -> failwith "preserve names for shadowable builtins and conversions");
  (match statements "return s[:], s[a:], s[:b], s[a:b][c]" with
   | [{it=Return [{it=Slice (_,None,None);_};{it=Slice (_,Some _,None);_};
                  {it=Slice (_,None,Some _);_};{it=Index ({it=Slice (_,Some _,Some _);_},_);_}];_}] -> ()
   | _ -> failwith "slices and index chaining");
  List.iter (fun s -> ignore (statements s))
    [ "if x:=f(); x {return} else if y {f()} else {}";
      "if ; true {}";
      "for i,j:=0,1; i<j; i,j = i+1,j-1 { if i==0 {continue}; break }";
      "for range 10 {}; for i := range n {}; for i,k = range s {}";
      "for {}; for ;; {}; for ; b; {}; for ok && ready() {}";
      "switch {}; switch true {}; switch ; {}; switch f(); {}";
      "m:=map[string]int{\"x\":1, \"y\":2,}; _=maps.Equal(m,maps.Clone(m))";
      "var m = make(map[string][]string); m[\"x\"]=[]string{\"y\"}";
      "if m:=map[string]int{}; m!=nil { maps.Copy(m,m) }";
      "var p struct{x, y int; data []byte}; p.x++; p.y += 2";
      "type A struct{ x int }; a := A{1}; if a == (A{1}) { a.x++ }";
      "if struct {b bool}{true}.b { _ = struct{}{} }";
      "p := struct{ A int }(v); return (struct{ A int })(p).A";
      "x := []byte(s); y := ([]byte)(s); copy(x,y); append(x,s...); clear(x)";
      "type S []int; s:=S{}; s = append(s,1,2); x:=make(S,5)";
      "a := [2]int(s); _ = [2]int{1,2}";
      "if test(A{}) { x:=A{} }; for range (A{}) {}; if a[A{}[0]] == y {}";
      "for ; b; x = z { t := A{1} }; switch x {case A{1}: break}";
      "switch {case a,b: switch x {default:}; case c:; default:}";
      "x &^= 5; x >>= 2; x <<= 3; x++; x--; x = ^y";
      "var (a,b int; c = 1); const (x = 1; y); {}; ;";
      "fmt.Println(\n s[0],\n (x+y),\n )";
      "return /*\n*/ foo()"];
  expect_error ~pos:(2,11) "package p\nvar 漢 = @";
  expect_error ~pos:(2,4) "package p\n// \xff";
  List.iter (fun directive ->
    expect_error ~pos:(2,3) ("package p\n//go:" ^ directive ^ "\nfunc f() {}"))
    [ "embed x.txt"; "embed"; "cgo_ldflag"; "cgo_import_dynamic x y";
      "cgo_export_static f"; "linkname f q.f"; "nowritebarrier";
      "nowritebarrierrec"; "yeswritebarrierrec"; "systemstack"; "noescape";
      "uintptrkeepalive"; "uintptrescapes"; "wasmimport m f"; "nosplit" ];
  expect_error ~pos:(2,5) "package p\n  //go:embed a\nvar x string";
  expect_error ~pos:(2,3) "package p\n//go:noinline\nvar x int";
  expect_error ~pos:(2,3) "package p\n//go:build linux\nfunc f() {}";
  expect_error "package p //go:noinline\nfunc f() {}";
  ignore (parse "//go:build !linux\n\npackage p\n//go:noinline\n//go:registerparams\nfunc f() {}");
  ignore (parse "package p\n//go:generate tool\n// go:linkname\n/*go:embed x*/\nvar s = \"//go:embed file\"");
  List.iter (fun (column,src) -> expect_error ~pos:(2,column) ("package p\nvar x = " ^ src))
    [13,"y[1::2]"; 15,"y[1:2:]"; 23,"append(a,b...,c)";
     16,"make([],2)"; 17,"[]int{1:}"; 17,"[]int{0,,1}"];
  List.iter expect_error
    [ "package p;;"; "package p\nvar x int\nimport \"fmt\"";
      "package p; func g(x int, int){}"; "package p; func f() (int, x bool, y) {}";
      "package p\nfunc f()\n{}"; "package p\nconst (x; y=1)";
      "package p\nvar x"; "package p\nconst (x int = 1; y bool)";
      "package p\nfunc f() { if true {}\nelse {} }";
      "package p\nfunc f() { if true\n{} }";
      "package p\nfunc f() { for ;; x := 1 {} }";
      "package p\nfunc f() { if x = true {} }";
      "package p\nfunc f() { (x) := 1 }";
      "package p\nfunc f() { for i += range 2 {} }";
      "package p\nfunc f() { a,b += 1,2 }";
      "package p\nfunc f() { println(1\n) }";
      "package p\nfunc f() { return 1, }";
      "package p\nfunc f() { x\ny := 1 { } }";
      "package p\nfunc f() { for true }";
      "package p\nfunc f() { switch {default: default:} }";
      "package p\nfunc f() { switch {case:} }";
      "package p\nfunc f() { switch {case x,:} }";
      "package p\nfunc f() { switch {case x: f() case y:} }";
      "package p\nfunc f() { switch {x++} }";
      "package p\nfunc f() { switch x = 1 {} }";
      "package p\nvar a [...]int"; "package p\nvar a []";
      "package p\nvar m map[]int"; "package p\nvar m map[string]";
      "package p\nvar m = map[string]int{\"a\":}"; "package p\nvar m=map[int]int{:2}";
      "package p\nvar m = make(map[int)"; "package p\nvar m = map[int]int{1:2 3:4}";
      "package p\nvar m map[p.]int"; "package p\nvar m map[p.Key]q.";
      "package p\nvar d time\n.Duration"; "package p\nvar d time..Duration";
      "package p\nvar f = func()"; "package p\nvar f = func() int";
      "package p\nvar f = func(x int,bool){}"; "package p\nvar f = func()\n{}";
      "package p\nvar f = func f() {}"; "package p\nvar f = func[T any](v T){}";
      "package p\nvar f = func() { x := }";
      "package p\nfunc f(a p.T, q.V) {}"; "package p\nfunc f() p.T.U {}";
      "package p\nvar m = map[int]float64{1:0x.8}"; "package p\nvar m=map[int]int{1:2\n}";
      "package p\nvar a = [1]int{1\n}"; "package p\nvar a = [1]int{0:}";
      "package p\nvar a = [2]int{,,}"; "package p\nvar a = [2]{}";
      "package p\nvar a = [2]int{1 2}"; "package p\nvar a = [2]int";
      "package p\nfunc f(){var p struct{X int}; p.X := 1}";
      "package p\ntype P struct{A}"; "package p\ntype P struct{*A}";
      "package p\ntype P struct{X int \"name\"}"; "package p\ntype P struct{A,B}";
      "package p\ntype P struct{X int, Y int}"; "package p\ntype P struct{A int B int}";
      "package p\ntype P struct{;}"; "package p\nvar x = struct{}";
      "package p\ntype X"; "package p\ntype X ="; "package p\ntype (A=B B=int)";
      "package p\nfunc f(){if x == A{} {}}"; "package p\nfunc f(){for range A{} {}}";
      "package p\nvar x = s[]"; "package p\nvar x = s[a,b]";
      "package p\nvar x = s[::b]"; "package p\nvar x = s[a:b:]";
      "package p\nvar x = s[a:b:c:d]"; "package p\nvar x = []int{a:}";
      "package p\nvar x = append(a,b...,c)"; "package p\nvar x = append(...a)";
      "package p\nvar x = append(a,b......)"; "package p\nvar x = make([],1)";
      "package p\n/*"; "package p //\x00"; "package p\n// \xef\xbb\xbf" ];
  List.iter (fun literal -> expect_error ("package p\nvar x = " ^ literal))
    [ "0b"; "0b2"; "0O8"; "0X_"; "0x_1_"; "08"; "0__1"; "0_x1"; "1__2"; "123_";
      "1._2"; "1_.2"; "1e"; "1e+"; "1e_2"; "1_e2"; "1e2_"; "0o7.1"; "0b1e2";
      "1p2"; "0x.p1"; "0x_.1p2"; "0x1.2"; "0x1p"; "0x1p-"; "0x1p_2"; "1.2i";
      "''"; "'aa'"; {|'\400'|}; {|'\uDEAD'|}; {|'\U00110000'|}; {|'\0'|}; {|'\"'|};
      {|"\'"|}; {|"\q"|}; {|"\x"|}; "\"\n\""; "`unterminated"; "'"; "\"\" \"\"";
      "\xff"; "e\xcc\x81"; "🍏" ];
  let lines src =
    match Parser.parse_all "test.go" src with
    | Ok _ -> failwith ("unexpected success: " ^ src)
    | Error errors -> List.map (fun (at,_) -> at.Diagnostic.line) errors
  in
  assert (lines "package p\nfunc f(){\nx := ;\ny := ;\n}\nvar z = ;" = [3;4;6]);
  assert (lines "package p\nfunc f(){\nm:=map[int]int{1:};\nvar x p.;\ny:=;\n}" = [3;4;5]);
  assert (lines "package p\nvar f=func(){\nx:=;\ny:=;\n}\nvar z=;" = [3;4;6]);
  assert (lines "package p\nfunc () A() {}\nfunc (a *T) B() {}\nfunc (x T) C(){ x:=; }" = [2;3;4]);
  assert (lines "package p\nfunc f(){\nL: x := ;\nbreak 2;\nM: goto L;\n}" = [3;4;5]);
  assert (lines "package p\nfunc f(){\nswitch {case 1: L: case 2: x:=;}\ny:=;\n}" = [3;3;4]);
  assert (lines "package p\nfunc f(){\nswitch x {case 0: y:=; case 1: x=;}\nvar z = ;\n}" = [3;3;4]);
  assert (lines "package p\nfunc f(){\nx := ;\nvar y = \"unterminated" = [3;4]);
  assert (lines "package p\nvar x = //\xff" = [2]);
  assert (lines "package p\nvar x = 1\n}\nvar y = 0b2" = [3;4]);
  assert (lines "package p\nfunc f(){\nx := []int{1:}\ny := v[1:2:]\nz := append(a,b...,c)\n}" = [3;4;5]);
  let repeated = String.concat "" (List.init 5000 (fun _ -> "x := ;\n")) in
  assert (List.length (lines ("package p\nfunc f(){\n" ^ repeated ^ "}")) = 10);
  let expression text = "package p\nvar x = " ^ text in
  let repeat n text = String.concat "" (List.init n (fun _ -> text)) in
  expect_error ("package p\nfunc f(){" ^ repeat 5000 "L:" ^ "}");
  expect_error ("package p\nvar m " ^ repeat 5000 "map[int]" ^ "int");
  expect_error (expression ("[]T" ^ repeat 5000 "{" ^ repeat 5000 "}"));
  expect_error (expression ("1." ^ String.make 9999 '1'));
  ignore (parse (expression (String.make 10_000 '0')));
  List.iter (fun text -> expect_error (expression text))
    [ String.make 10_001 '0'; repeat 5000 "!" ^ "true";
      repeat 5000 "(" ^ "y" ^ repeat 5000 ")";
      "y" ^ repeat 5000 "+1"; "y" ^ repeat 5000 "[0]" ];
  (* Deterministic byte insertion covers invalid UTF-8, delimiters, comments
     and escapes. Both valid parses and diagnosed rejections are acceptable. *)
  let input = "package p\nfunc f(δ int) { /* c */ x := \"\\xff\"; println(x[δ]) }" in
  for pos = 0 to String.length input do
    for byte = 0 to 255 do
      let src = String.sub input 0 pos ^ String.make 1 (Char.chr byte)
                ^ String.sub input pos (String.length input - pos) in
      match parse src with
      | _ -> ()
      | exception Diagnostic.Error (at, msg) ->
          assert (msg <> "" && at.file = "test.go" && at.line > 0 && at.column > 0)
    done
  done;
  print_endline "frontend syntax and literal tests passed"
