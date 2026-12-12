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
  "--version", Arg.Unit (fun () -> print_endline "gocaml dev (linux/amd64, Go 1.22 target)"; exit 0),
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
  let pid = Unix.create_process prog (Array.of_list (prog::args))
    stdin Unix.stdout Unix.stderr in
  match snd (Unix.waitpid [] pid) with
  | Unix.WEXITED 0 -> ()
  | Unix.WEXITED n -> failwith (Printf.sprintf "%s exited with status %d" prog n)
  | _ -> failwith (prog ^ " interrupted")

let temporary ?temp_dir ext f =
  let path = Filename.temp_file ?temp_dir "gocaml-" ext in
  Fun.protect ~finally:(fun () -> try Sys.remove path with Sys_error _ -> ()) (fun () -> f path)

let target () =
  match !dest, !mode with
  | Some path,_ -> path
  | None,Llvm -> "a.ll"
  | None,Assembly -> "a.s"
  | None,Object -> "a.o"
  | _ -> "a.out"

let emit (program:Ir.program) =
  let handle (v:Ir.var) = match v.ty with Ir.Handle _ -> true | _ -> false in
  let needs_std = List.exists handle program.globals || List.exists (fun f ->
    List.exists handle (f.Ir.params @ f.locals) ||
    match f.body with [Ir.Bridge _] -> true | _ -> false) program.funcs in
  let libraries = if needs_std && !mode=Executable then (
    let archive = Catalog.archive () in
    if not (Sys.file_exists archive) then failwith "standard library missing (run make stdlib)";
    [archive;"-pthread";"-lm";"-ldl"]) else [] in
  let out = target () in
  let stream = out="-" && (!mode=Llvm || !mode=Assembly) in
  if out="-" && not stream then failwith "-o - requires --emit-llvm or -S";
  if not stream && Sys.file_exists out then (
    let path = Unix.realpath out in
    if List.exists (fun f -> Unix.realpath f = path) !files then
      failwith "output would overwrite an input file";
    if (Unix.stat out).st_kind <> Unix.S_REG then failwith "output must be a regular file");
  let dir = if stream then Filename.get_temp_dir_name () else Filename.dirname out in
  temporary ~temp_dir:dir ".part" (fun output ->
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
             if !mode <> Executable then
               codegen ir (if !mode=Assembly then "asm" else "obj") output
             else temporary ".o" (fun obj ->
               codegen ir "obj" obj;
               temporary ".o" (fun runtime ->
                 write runtime Runtime_data.object_code;
                 run "clang" ([obj;runtime] @ libraries @ ["-o";output])))));
      if stream then print_string (read output) else Unix.rename output out))

let compile () =
  Arg.parse options (fun f -> files := f :: !files) "Usage: gocaml [options] FILE.go ...";
  if !files=[] then failwith "no input files";
  if !mode=Check && !dest<>None then failwith "--check cannot produce an output file";
  let errors = ref false in
  let seen = Hashtbl.create 16 in
  let parse file =
    let path = Unix.realpath file in
    if Hashtbl.mem seen path then
      Diagnostic.error {file;line=1;column=1} "duplicate input file";
    Hashtbl.add seen path ();
    match Parser.parse_all file (read file) with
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
  if !mode<>Check then emit program

let () =
  let die msg = prerr_endline msg; exit 1 in
  try compile () with
  | Diagnostic.Error (loc,msg) -> die (Diagnostic.format loc msg)
  | Sys_error msg | Failure msg -> die ("gocaml: " ^ msg)
  | Unix.Unix_error (err,fn,arg) ->
      die (Printf.sprintf "gocaml: %s %s: %s" fn arg (Unix.error_message err))
  | Stack_overflow -> die "gocaml: input exceeds compiler recursion limit"
