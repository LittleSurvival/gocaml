open Driver

let mode = ref Executable
let select m =
  if !mode <> Executable then raise (Arg.Bad "choose only one output mode");
  mode := m
let optimize = ref false
let dest = ref None
let files = ref []
let packages = ref []
let source_package spec =
  match String.index_opt spec '=' with
  | Some pos when pos>0 && pos<String.length spec-1 ->
      let path = String.sub spec 0 pos in
      let file = String.sub spec (pos+1) (String.length spec-pos-1) in
      packages := (path,file) :: !packages
  | _ -> raise (Arg.Bad "--package requires IMPORTPATH=FILE.go")
let options = [
  "--package", Arg.String source_package, "IMPORTPATH=FILE.go Compile an imported source file (repeatable)";
  "--check", Arg.Unit (fun () -> select Check), " Parse and check a Go package";
  "--emit-llvm", Arg.Unit (fun () -> select Llvm), " Emit verified textual LLVM IR";
  "-S", Arg.Unit (fun () -> select Assembly), " Emit assembly";
  "-c", Arg.Unit (fun () -> select Object), " Emit a relocatable object";
  "-O0", Arg.Clear optimize, " Disable LLVM optimizations (default)";
  "-O2", Arg.Set optimize, " Enable the LLVM O2 pipeline";
  "-o", Arg.String (fun path -> dest := Some path), "PATH Output path";
  "--version", Arg.Unit (fun () -> Printf.printf "gocaml dev (%s, Go 1.22 target)\n" Target.name; exit 0),
  " Print target information"
]

let target () =
  match !dest, !mode with
  | Some path,_ -> path
  | None,Llvm -> "a.ll"
  | None,Assembly -> "a.s"
  | None,Object -> if Sys.win32 then "a.obj" else "a.o"
  | _ -> if Sys.win32 then "a.exe" else "a.out"

let compile () =
  Arg.parse options (fun f -> files := f :: !files) "Usage: gocaml [options] FILE.go ...";
  if !files=[] then failwith "no input files";
  if !mode=Check && !dest<>None then failwith "--check cannot produce an output file";
  let errors = ref false in
  let seen = Hashtbl.create 16 in
  let parse file =
    match Driver.parse seen file with
    | Ok tree -> Some tree
    | Error diagnostics ->
        errors := true;
        List.iter (fun (at,msg) -> prerr_endline (Diagnostic.format at msg)) diagnostics;
        None in
  let inputs = List.filter_map parse (List.rev !files) in
  let packages = List.filter_map (fun (path,file) ->
    Option.map (fun f -> path,f) (parse file)) (List.rev !packages) in
  if !errors then exit 1;
  let program = Sema.compile ~packages ~executable:(!mode<>Check) inputs |> Erase.program in
  Verify.check program;
  if !mode<>Check then emit ~mode:!mode ~optimize:!optimize ~out:(target ()) seen program

let () = Driver.protect ~name:"gocaml" ~format:Diagnostic.format compile
