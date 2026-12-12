open Lexer

let canonical = function
  | Ident name -> "id:" ^ name
  | Symbol text -> text
  | Number value -> "int:" ^ Z.to_string value
  | FloatLit text -> "float:" ^ text
  | RuneLit value -> "rune:" ^ string_of_int value
  | StringLit text -> "str:" ^ text
  | Eof -> "EOF"

let () =
  let source = In_channel.with_open_bin Sys.argv.(1) In_channel.input_all in
  let lexer = create "test.go" source in
  let buf = Buffer.create 80 in
  let rec compare n =
    match next lexer with
    | {it=Eof; _} ->
        if In_channel.input_line stdin <> None then failwith "early EOF";
        Printf.printf "%d tokens match Go scanner positions and values\n" n
    | {at; it} ->
        Buffer.clear buf;
        Printf.bprintf buf "%d:%d " at.line at.column;
        String.iter (fun c -> Printf.bprintf buf "%02x" (Char.code c)) (canonical it);
        let actual = Buffer.contents buf in
        let expected = read_line () in
        if actual <> expected then failwith
          (Printf.sprintf "token %d, expected %s, got %s" n expected actual);
        compare (n+1)
  in
  compare 0
