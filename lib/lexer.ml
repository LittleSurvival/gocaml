open Diagnostic

type kind =
  | Symbol of string   (* keywords or punctuation *)
  | Ident of string
  | Number of Z.t
  | FloatLit of string
  | RuneLit of int
  | StringLit of string
  | Eof

type token = kind Ast.node
type t = {
  file : string;
  source : string;
  mutable offset : int;
  mutable line : int;
  mutable bol : int;
  mutable insert_semi : bool;
  mutable before_package : bool;
  mutable function_hint : (loc * string) option;
}

let position s = { file = s.file; line = s.line; column = s.offset - s.bol + 1 }
let eof s = s.offset = String.length s.source
let peek s n = if s.offset + n < String.length s.source then s.source.[s.offset + n] else '\000'
let advance s = s.offset <- s.offset + 1
let newline s =
  advance s;
  s.bol <- s.offset;
  s.line <- s.line + 1

(* Validate the whole source including bytes inside discarded comments. Column
   offsets are one-based byte positions, as in go/token.Position. *)
let create file source =
  let start = if String.starts_with ~prefix:"\xef\xbb\xbf" source then 3 else 0 in
  let s = { file; source; offset=start; line=1; bol=0; insert_semi=false;
            before_package=true; function_hint=None } in
  while not (eof s) do
    match peek s 0 with
    | '\000' -> error (position s) "NUL byte in source"
    | '\n' -> newline s
    | '\128'..'\255' ->
        let d = String.get_utf_8_uchar source s.offset in
        if not (Uchar.utf_decode_is_valid d) then error (position s) "invalid UTF-8";
        if Uchar.to_int (Uchar.utf_decode_uchar d) = 0xfeff then
          error (position s) "byte order mark outside start of file";
        s.offset <- s.offset + Uchar.utf_decode_length d
    | _ -> advance s
  done;
  { s with offset=start; line=1; bol=0 }

let keyword = function
  | "break" | "case" | "chan" | "const" | "continue" | "default" | "defer"
  | "else" | "fallthrough" | "for" | "func" | "go" | "goto" | "if" | "import"
  | "interface" | "map" | "package" | "range" | "return" | "select" | "struct"
  | "switch" | "type" | "var" -> true
  | _ -> false

let ends_statement = function
  | Ident _ | Number _ | FloatLit _ | RuneLit _ | StringLit _
  | Symbol ("break" | "continue" | "fallthrough" | "return" | "++" | "--" | ")" | "]" | "}") -> true
  | _ -> false

(* cmd/compile/internal/noder and syntax/scanner.go recognize //go: only
   in a line comment. Do not quietly discard directives affecting linkage,
   embedded data, pointer lifetime or runtime invariants. *)
let directive s =
  if peek s 2 = 'g' && peek s 3 = 'o' && peek s 4 = ':' then (
    let at = { (position s) with column=s.offset - s.bol + 3 } in
    let start =
      if s.bol = 0 && String.starts_with ~prefix:"\xef\xbb\xbf" s.source then 3
      else s.bol
    in
    for i = start to s.offset - 1 do
      match s.source.[i] with
      | ' ' | '\t' | '\r' -> ()
      | _ -> error at "misplaced compiler directive"
    done;
    let rec word n =
      match peek s n with
      | ' ' | '\t' | '\n' | '\r' | '\000' -> String.sub s.source (s.offset+5) (n-5)
      | _ -> word (n+1)
    in
    let name = word 5 in
    match name with
    | "systemstack" | "nowritebarrier" | "nowritebarrierrec" | "yeswritebarrierrec" ->
        error at "//go:%s only allowed in runtime" name
    | "embed" | "linkname" | "noescape" | "uintptrescapes" | "uintptrkeepalive"
    | "notinheap" | "nosplit" | "wasmimport" | "wasmexport" | "debug" ->
        error at "unsupported //go:%s directive" name
    | _ when String.starts_with ~prefix:"cgo_" name ->
        error at "unsupported //go:%s directive" name
    | "build" when not s.before_package -> error at "misplaced //go:build directive"
    | "noinline" | "registerparams" | "nocheckptr" | "norace" ->
        s.function_hint <- Some (at,name)
    (* Explicit input files bypass build selection. Other tools can use
       their own directives, e.g. go:generate, without affecting code. *)
    | _ -> ()
  )

(* A block comment contributes a newline at its first LF, even if the next
   token starts on the same line as the closing delimiter. *)
let rec skip s =
  match peek s 0, peek s 1 with
  | (' ' | '\t' | '\r'), _ -> advance s; skip s
  | '\n', _ ->
      let at = position s in
      newline s;
      if s.insert_semi then Some at else skip s
  | '/', '/' ->
      directive s;
      while not (eof s) && peek s 0 <> '\n' do advance s done;
      skip s
  | '/', '*' ->
      let at = position s in
      s.offset <- s.offset + 2;
      let first = ref None in
      while peek s 0 <> '*' || peek s 1 <> '/' do
        if eof s then error at "unterminated comment";
        if peek s 0 = '\n' then (
          if !first = None then first := Some (position s);
          newline s
        ) else advance s
      done;
      s.offset <- s.offset + 2;
      if s.insert_semi && !first <> None then !first else skip s
  | '\000', _ when s.insert_semi -> Some (position s)
  | _ -> None

let is_ident_char s first =
  match peek s 0 with
  | 'a'..'z' | 'A'..'Z' | '_' -> true
  | '0'..'9' -> not first
  | '\128'..'\255' ->
      let u = Uchar.utf_decode_uchar (String.get_utf_8_uchar s.source s.offset) in
      (* Match Go 1.22's Unicode 15.0 tables on newer Uucp installations. *)
      (match Uucp.Age.age u with
       | `Version (major, minor) when (major,minor) <= (15,0) ->
           (match Uucp.Gc.general_category u with
            | `Lu | `Ll | `Lt | `Lm | `Lo -> true
            | `Nd -> not first
            | _ -> false)
       | _ -> false)
  | _ -> false

let identifier s =
  let start = s.offset in
  while is_ident_char s false do
    let d = String.get_utf_8_uchar s.source s.offset in
    s.offset <- s.offset + Uchar.utf_decode_length d
  done;
  let word = String.sub s.source start (s.offset - start) in
  if keyword word then Symbol word else Ident word

let digit = function
  | '0'..'9' as c -> Char.code c - Char.code '0'
  | 'a'..'f' as c -> Char.code c - Char.code 'a' + 10
  | 'A'..'F' as c -> Char.code c - Char.code 'A' + 10
  | _ -> 16

let number s =
  let at = position s in
  let literal_start = s.offset in
  let base, prefix =
    match peek s 0, peek s 1 with
    | '0', ('x'|'X') -> 16, 2
    | '0', ('b'|'B') -> 2, 2
    | '0', ('o'|'O') -> 8, 2
    | _ -> 10, 0
  in
  (* A leading zero only denotes octal once we know this is an integer.
     For example, 09 is invalid but 09e1 is a decimal float. *)
  let leading_zero = prefix=0 && peek s 0='0' in
  s.offset <- s.offset + prefix;
  let digits radix allow_prefix_separator =
    let start = s.offset in
    let rec scan () =
      match peek s 0 with
      | c when digit c < radix -> advance s; scan ()
      | '_' ->
          if (s.offset=start && not allow_prefix_separator) || digit (peek s 1) >= radix then
            error (position s) "'_' must separate digits";
          advance s; scan ()
      | '0'..'9' as c -> error (position s) "invalid digit %c in base %d" c radix
      | _ -> s.offset > start
    in
    scan ()
  in
  let integer = digits base (prefix<>0) in
  let dot = peek s 0='.' in
  let fraction = dot && (
    if base=2 || base=8 then error (position s) "invalid radix point in base %d" base;
    advance s;
    digits base false)
  in
  if not (integer || fraction) then error (position s) "expected base-%d digit" base;
  let exponent = match peek s 0 with
    | ('e'|'E'|'p'|'P') as e ->
        let wanted = if e='e' || e='E' then 10 else 16 in
        if base<>wanted then error (position s) "exponent %c requires base %d" e wanted;
        advance s;
        if peek s 0='+' || peek s 0='-' then advance s;
        if not (digits 10 false) then error (position s) "expected exponent digits";
        true
    | _ when dot && base=16 -> error (position s) "hexadecimal float requires a p exponent"
    | _ -> false
  in
  if peek s 0='i' then error at "imaginary literals are not supported";
  (* Match the Go 1.22 types2/expr.go limit before allocating a bignum. *)
  let len = s.offset - literal_start in
  if len > 10_000 then error at "excessively long numeric literal";
  if dot || exponent then FloatLit (String.sub s.source literal_start len)
  else (
    if leading_zero then
      for i = literal_start+1 to s.offset-1 do
        match s.source.[i] with
        | '8'|'9' as c ->
            error {at with column=at.column+i-literal_start} "invalid digit %c in base 8" c
        | _ -> ()
      done;
    let radix = if leading_zero then 8 else base in
    let start = literal_start+prefix in
    let start = if s.source.[start]='_' then start+1 else start in
    Number (Z.of_substring_base radix s.source ~pos:start ~len:(s.offset-start)))

let escape s quote =
  let at = position s in
  advance s;
  let n_digits base count =
    let value = ref 0 in
    for _ = 1 to count do
      let d = digit (peek s 0) in
      if d >= base then error (position s) "expected base-%d digit in escape" base;
      value := !value * base + d;
      advance s
    done;
    !value
  in
  match peek s 0 with
  | '0'..'7' ->
      let n = n_digits 8 3 in
      if n > 255 then error at "octal escape exceeds one byte";
      n, true
  | 'x' -> advance s; n_digits 16 2, true
  | ('u'|'U') as c ->
      advance s;
      let n = n_digits 16 (if c='u' then 4 else 8) in
      if not (Uchar.is_valid n) then error at "invalid Unicode code point";
      n, false
  | c ->
      let value = match c with
        | 'a' -> 7 | 'b' -> 8 | 'f' -> 12 | 'n' -> 10 | 'r' -> 13 | 't' -> 9 | 'v' -> 11
        | c when c = '\\' || c = quote -> Char.code c
        | _ -> error at "invalid escape sequence"
      in
      advance s;
      value, true

let quoted s quote =
  let at = position s in
  advance s;
  let take () =
    if eof s || peek s 0 = '\n' then error at "unterminated literal";
    if peek s 0 = '\\' then escape s quote
    else (
      let d = String.get_utf_8_uchar s.source s.offset in
      s.offset <- s.offset + Uchar.utf_decode_length d;
      Uchar.to_int (Uchar.utf_decode_uchar d), false
    )
  in
  if quote = '\'' then (
    if peek s 0 = quote then error at "empty rune literal";
    let r, _ = take () in
    if peek s 0 <> quote then error at "expected a single rune inside quotes";
    advance s;
    RuneLit r
  ) else (
    let buf = Buffer.create 32 in
    while peek s 0 <> quote do
      let n, byte = take () in
      if byte then Buffer.add_char buf (Char.chr n)
      else Buffer.add_utf_8_uchar buf (Uchar.of_int n)
    done;
    advance s;
    StringLit (Buffer.contents buf)
  )

let raw_string s =
  let at = position s in
  advance s;
  let buf = Buffer.create 32 in
  while peek s 0 <> '`' do
    match peek s 0 with
    | '\000' -> error at "unterminated raw string"
    | '\r' -> advance s
    | '\n' -> Buffer.add_char buf '\n'; newline s
    | c -> Buffer.add_char buf c; advance s
  done;
  advance s;
  StringLit (Buffer.contents buf)

let operator s =
  let width =
    match peek s 0, peek s 1, peek s 2 with
    | '.', '.', '.' | '<', '<', '=' | '>', '>', '=' | '&', '^', '=' -> 3
    | ('+'|'-'|'*'|'/'|'%'|'&'|'|'|'^'|'<'|'>'|'='|'!'|':'), '=', _
    | '+', '+', _ | '-', '-', _ | '<', '<', _ | '>', '>', _ | '&', '^', _
    | '&', '&', _ | '|', '|', _ | '<', '-', _ -> 2
    | ('+'|'-'|'*'|'/'|'%'|'&'|'|'|'^'|'<'|'>'|'='|'!'|':'|'('|')'|'['|']'|'{'|'}'|','|';'|'.'|'~'), _, _ -> 1
    | _ ->
        let u = Uchar.utf_decode_uchar (String.get_utf_8_uchar s.source s.offset) in
        error (position s) "invalid character U+%04X" (Uchar.to_int u)
  in
  let word = String.sub s.source s.offset width in
  s.offset <- s.offset + width;
  Symbol word

let next s : token =
  let at, it = match skip s with
    | Some at -> at, Symbol ";"
    | None ->
        let at = position s in
        let kind = match peek s 0 with
          | '\000' -> Eof
          | '"' | '\'' as q -> quoted s q
          | '`' -> raw_string s
          | '0'..'9' -> number s
          | '.' when digit (peek s 1) < 10 -> number s
          | _ when is_ident_char s true -> identifier s
          | _ -> operator s
        in
        at, kind
  in
  (match s.function_hint, it with
   | Some _, Symbol "func" -> s.function_hint <- None
   | Some (loc,name), _ -> error loc "misplaced //go:%s directive" name
   | None, _ -> ());
  s.before_package <- false;
  s.insert_semi <- ends_statement it;
  { at; it }
