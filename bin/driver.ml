type mode = Check | Llvm | Assembly | Object | Executable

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
let staged_output mode dir f =
  temporary ~temp_dir:dir ".part" (fun path ->
    if not (Sys.win32 && mode=Executable) then f path else
    let subdir = path ^ ".d" in
    Unix.mkdir subdir 0o700;
    let exe = Filename.concat subdir "program.exe" in
    Fun.protect ~finally:(fun () ->
      if Target.file_exists exe then Sys.remove exe;
      Unix.rmdir subdir) (fun () -> f exe))

(* Windows accepts different spellings for the same file. Also protect
   package sources and hard links before replacing any existing output. *)
let identity path (s:Unix.stats) =
  if s.st_ino <> 0 then `Id (s.st_dev,s.st_ino)
  else `Path (Unix.realpath path)

let parse ?(signed_literals=false) seen file =
  let native = Target.path file in
  let path = identity native (Unix.stat native) in
  if Hashtbl.mem seen path then
    Diagnostic.error {file;line=1;column=1} "duplicate input file";
  Hashtbl.add seen path ();
  Parser.parse_all ~signed_literals file (read native)

let emit ?(debug=false) ~mode ~optimize ~out inputs (program:Ir.program) =
  let needs_std = Ir.needs_std program in
  let libraries = if needs_std && mode=Executable then (
    let archive = Catalog.archive () in
    if not (Target.file_exists archive) then
      failwith ("standard library missing (run " ^ Target.build_sdk ^ ")");
    archive :: Target.sdk_libraries) else [] in
  let stream = out="-" && (mode=Llvm || mode=Assembly) in
  if out="-" && not stream then failwith "-o - requires --emit-llvm or -S";
  let out = if stream then out else Target.path out in
  if not stream then
    Option.iter (fun (stat:Unix.stats) ->
      if Hashtbl.mem inputs (identity out stat) then
        failwith "output would overwrite an input file";
      if stat.st_kind <> Unix.S_REG then failwith "output must be a regular file")
      (Target.stat_opt out);
  let dir = if stream then Filename.get_temp_dir_name () else Filename.dirname out in
  staged_output mode dir (fun output ->
    temporary ".ll" (fun source ->
      let module_ir = Llvm.emit ~optimize program in
      if debug then prerr_string module_ir;
      write source module_ir;
      let passes = if optimize then "verify,default<O2>,verify" else "verify" in
      let lower path =
        (* LLVM uses the input path as its module ID. Keep temporary names
           out of both textual IR and the native object's file symbol. *)
        let stdin = Unix.openfile source [Unix.O_RDONLY; Unix.O_CLOEXEC] 0 in
        Fun.protect ~finally:(fun () -> Unix.close stdin) (fun () ->
          run ~stdin "opt" ["-S"; "-passes=" ^ passes; "-"; "-o"; path]) in
      let codegen ir filetype path =
        run "llc" [if optimize then "-O=2" else "-O=0"; "-relocation-model=pic";
                   "-filetype=" ^ filetype; ir; "-o"; path] in
      (match mode with
       | Check -> assert false
       | Llvm -> lower output
       | Assembly | Object | Executable ->
           temporary ".ll" (fun ir ->
             lower ir;
             if mode=Assembly && not needs_std then
               (* Pull in just the reachable C runtime. Its internal symbols
                  also permit existing callers to link a separate runtime. *)
               temporary ".bc" (fun runtime ->
                 write runtime Runtime_data.bitcode;
                 temporary ".bc" (fun linked ->
                   run "llvm-link" ["--internalize"; "--only-needed"; ir; runtime; "-o"; linked];
                   codegen linked "asm" output))
             else if mode <> Executable then
               codegen ir (if mode=Assembly then "asm" else "obj") output
             else temporary ".o" (fun obj ->
               codegen ir "obj" obj;
               temporary ".o" (fun runtime ->
                 write runtime Runtime_data.object_code;
                 run "clang" (Target.link_flags @ [obj;runtime] @ libraries @ ["-o";output])))));
      if stream then (set_binary_mode_out stdout true; print_string (read output))
      else Unix.rename output out))

let protect ~name ~format compile =
  let die msg = prerr_endline msg; exit 1 in
  try compile () with
  | Diagnostic.Error (loc,msg) -> die (format loc msg)
  | Sys_error msg | Failure msg -> die (name ^ ": " ^ msg)
  | Unix.Unix_error (err,fn,arg) ->
      die (Printf.sprintf "%s: %s %s: %s" name fn arg (Unix.error_message err))
  | Stack_overflow -> die (name ^ ": input exceeds compiler recursion limit")
