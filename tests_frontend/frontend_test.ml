open Ast

let parse = Parser.parse "test.go"

let expect_error ?pos src =
  match parse src with
  | _ -> failwith (Printf.sprintf "accepted %S" src)
  | exception Diagnostic.Error (at, msg) ->
      if msg = "" || at.file <> "test.go" || at.line < 1 || at.column < 1 ||
         (match pos with None -> false | Some p -> p <> (at.line,at.column))
      then failwith (Diagnostic.format at msg ^ " in " ^ src)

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
   | [{params = [Some a,t; Some b,u; Some _,v]; results = [Some _,_; Some _,_]; _};
      {params = [None,_; None,_]; results = [None,_; None,_]; _}] ->
       assert (a.it="值२" && b.it="β" && t.it="int" && t=u && v.it="bool")
   | _ -> failwith "function signatures");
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
   | [{it=Switch (Some {it=Expr _;_},None,[Some [_],[{it=Break;_}]]);_}] -> ()
   | _ -> failwith "switch semicolon insertion");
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
      "switch {case a,b: switch x {default:}; case c:; default:}";
      "x &^= 5; x >>= 2; x <<= 3; x++; x--; x = ^y";
      "var (a,b int; c = 1); const (x = 1; y); {}; ;";
      "fmt.Println(\n s[0],\n (x+y),\n )";
      "return /*\n*/ foo()"];
  expect_error ~pos:(2,11) "package p\nvar 漢 = @";
  expect_error ~pos:(2,4) "package p\n// \xff";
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
      "package p\nvar x = s[]"; "package p\nvar x = s[a,b]";
      "package p\nvar x = s[::b]"; "package p\nvar x = s[a:b:c]";
      "package p\n/*"; "package p //\x00"; "package p\n// \xef\xbb\xbf" ];
  List.iter (fun literal -> expect_error ("package p\nvar x = " ^ literal))
    [ "0b"; "0b2"; "0O8"; "0X_"; "0x_1_"; "08"; "0__1"; "0_x1"; "1__2"; "123_";
      "''"; "'aa'"; {|'\400'|}; {|'\uDEAD'|}; {|'\U00110000'|}; {|'\0'|}; {|'\"'|};
      {|"\'"|}; {|"\q"|}; {|"\x"|}; "\"\n\""; "`unterminated"; "'"; "\"\" \"\"";
      "\xff"; "e\xcc\x81"; "🍏" ];
  let expression text = "package p\nvar x = " ^ text in
  let repeat n text = String.concat "" (List.init n (fun _ -> text)) in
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
