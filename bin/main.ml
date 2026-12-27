type mode = Check | Llvm | Assembly | Object | Executable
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

let read path =
  let ch = open_in_bin path in
  Fun.protect ~finally:(fun () -> close_in_noerr ch) (fun () ->
    really_input_string ch (in_channel_length ch))

let write path data =
  let ch = open_out_bin path in
  Fun.protect ~finally:(fun () -> close_out_noerr ch) (fun () ->
    output_string ch data; close_out ch)

let run ?(stdin=Unix.stdin) prog args =
  let prog = Target.tool prog in
  let pid = Unix.create_process prog (Array.of_list (prog::args))
    stdin Unix.stdout Unix.stderr in
  match snd (Unix.waitpid [] pid) with
  | Unix.WEXITED 0 -> ()
  | Unix.WEXITED n -> failwith (Printf.sprintf "%s exited with status %d" prog n)
  | _ -> failwith (prog ^ " interrupted")

let temporary ?(temp_dir=Filename.get_temp_dir_name ()) ext f =
  let path = Filename.temp_file ~temp_dir:(Target.path temp_dir) "gocaml-" ext in
  Fun.protect ~finally:(fun () -> try Sys.remove path with Sys_error _ -> ()) (fun () -> f path)

(* The PE export table records the executable's basename. Keep it stable
   across builds without sharing a linker output between concurrent jobs. *)
let staged_output dir f =
  temporary ~temp_dir:dir ".part" (fun path ->
    if not (Sys.win32 && !mode=Executable) then f path else
    let subdir = path ^ ".d" in
    Unix.mkdir subdir 0o700;
    let exe = Filename.concat subdir "program.exe" in
    Fun.protect ~finally:(fun () ->
      if Target.file_exists exe then Sys.remove exe;
      Unix.rmdir subdir) (fun () -> f exe))

let target () =
  match !dest, !mode with
  | Some path,_ -> path
  | None,Llvm -> "a.ll"
  | None,Assembly -> "a.s"
  | None,Object -> if Sys.win32 then "a.obj" else "a.o"
  | _ -> if Sys.win32 then "a.exe" else "a.out"

(* Windows accepts different spellings for the same file. Also protect
   package sources and hard links before replacing any existing output. *)
let identity path (s:Unix.stats) =
  if s.st_ino <> 0 then `Id (s.st_dev,s.st_ino)
  else `Path (Unix.realpath path)

let emit inputs (program:Ir.program) =
  let needs_std = Ir.needs_std program in
  let libraries = if needs_std && !mode=Executable then (
    let archive = Catalog.archive () in
    if not (Target.file_exists archive) then
      failwith ("standard library missing (run " ^ Target.build_sdk ^ ")");
    archive :: Target.sdk_libraries) else [] in
  let out = target () in
  let stream = out="-" && (!mode=Llvm || !mode=Assembly) in
  if out="-" && not stream then failwith "-o - requires --emit-llvm or -S";
  let out = if stream then out else Target.path out in
  if not stream then
    Option.iter (fun (stat:Unix.stats) ->
      if Hashtbl.mem inputs (identity out stat) then
        failwith "output would overwrite an input file";
      if stat.st_kind <> Unix.S_REG then failwith "output must be a regular file")
      (Target.stat_opt out);
  let dir = if stream then Filename.get_temp_dir_name () else Filename.dirname out in
  staged_output dir (fun output ->
    temporary ".ll" (fun source ->
      write source (Llvm.emit ~optimize:!optimize program);
      let passes = if !optimize then "verify,default<O2>,verify" else "verify" in
      let lower path =
        (* LLVM uses the input path as its module ID. Keep temporary names
           out of both textual IR and the native object's file symbol. *)
        let stdin = Unix.openfile source [Unix.O_RDONLY; Unix.O_CLOEXEC] 0 in
        Fun.protect ~finally:(fun () -> Unix.close stdin) (fun () ->
          run ~stdin "opt" ["-S"; "-passes=" ^ passes; "-"; "-o"; path]) in
      let codegen ir filetype path =
        run "llc" [if !optimize then "-O=2" else "-O=0"; "-relocation-model=pic";
                   "-filetype=" ^ filetype; ir; "-o"; path] in
      (match !mode with
       | Check -> assert false
       | Llvm -> lower output
       | Assembly | Object | Executable ->
           temporary ".ll" (fun ir ->
             lower ir;
             if !mode=Assembly && not needs_std then
               (* Pull in just the reachable C runtime. Its internal symbols
                  also permit existing callers to link a separate runtime. *)
               temporary ".bc" (fun runtime ->
                 write runtime Runtime_data.bitcode;
                 temporary ".bc" (fun linked ->
                   run "llvm-link" ["--internalize"; "--only-needed"; ir; runtime; "-o"; linked];
                   codegen linked "asm" output))
             else if !mode <> Executable then
               codegen ir (if !mode=Assembly then "asm" else "obj") output
             else temporary ".o" (fun obj ->
               codegen ir "obj" obj;
               temporary ".o" (fun runtime ->
                 write runtime Runtime_data.object_code;
                 run "clang" (Target.link_flags @ [obj;runtime] @ libraries @ ["-o";output])))));
      if stream then (set_binary_mode_out stdout true; print_string (read output))
      else Unix.rename output out))

let compile () =
  Arg.parse options (fun f -> files := f :: !files) "Usage: gocaml [options] FILE.go ...";
  if !files=[] then failwith "no input files";
  if !mode=Check && !dest<>None then failwith "--check cannot produce an output file";
  let errors = ref false in
  let seen = Hashtbl.create 16 in
  let parse file =
    let native = Target.path file in
    let path = identity native (Unix.stat native) in
    if Hashtbl.mem seen path then
      Diagnostic.error {file;line=1;column=1} "duplicate input file";
    Hashtbl.add seen path ();
    match Parser.parse_all file (read native) with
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
  if !mode<>Check then emit seen program

let () =
  let die msg = prerr_endline msg; exit 1 in
  try compile () with
  | Diagnostic.Error (loc,msg) -> die (Diagnostic.format loc msg)
  | Sys_error msg | Failure msg -> die ("gocaml: " ^ msg)
  | Unix.Unix_error (err,fn,arg) ->
      die (Printf.sprintf "gocaml: %s %s: %s" fn arg (Unix.error_message err))
  | Stack_overflow -> die "gocaml: input exceeds compiler recursion limit"
