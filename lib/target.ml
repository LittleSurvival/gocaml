(* Both native targets use 64-bit Go int, uint and uintptr. *)
let os = if Sys.win32 then "windows" else "linux"
let arch = "amd64"
let name = os ^ "/" ^ arch
let triple = if Sys.win32 then "x86_64-w64-windows-gnu" else "x86_64-pc-linux-gnu"
let build_sdk = if Sys.win32 then "build.cmd stdlib" else "make stdlib"
let sdk_libraries =
  if Sys.win32 then ["-lntdll"; "-lws2_32"; "-lwinmm"; "-lsynchronization"]
  else ["-pthread"; "-lm"; "-ldl"]
let link_flags =
  (* GNU ld.bfd may convert non-ASCII paths through the system code page. *)
  if Sys.win32 then
    ["--target=" ^ triple; "-fuse-ld=lld"; "-Wl,--no-insert-timestamp";
     (* Reserve the same 8 MiB as a typical Linux main stack. Windows
        commits pages lazily. The runtime does not grow stacks itself. *)
     "-Wl,--stack,8388608"]
  else []

(* A drive-relative path such as C:tools still depends on the caller's
   working directory. Only drive roots and UNC paths qualify for tools. *)
let separator s i = String.length s>i && (s.[i]='\\' || s.[i]='/')
let drive s = String.length s>=2 && s.[1]=':'
let absolute s =
  (drive s && separator s 2) || (separator s 0 && separator s 1)

(* LLVM treats relative names beginning with '-' or '@' as options or
   response files. Use absolute Windows paths, leaving space for compiler
   temporary names below MAX_PATH. Extended paths require backslashes and
   do not expand dot components. Never resolve a final output symlink. *)
let path name =
  if not Sys.win32 || name="" then name else
  let full =
    if absolute name then name else
    let cwd = Sys.getcwd () in
    if drive name then (
      if drive cwd && Char.uppercase_ascii name.[0] = Char.uppercase_ascii cwd.[0] then
        Filename.concat cwd (String.sub name 2 (String.length name-2))
      else name)
    else if separator name 0 then
      if drive cwd then String.sub cwd 0 2 ^ name else name
    else Filename.concat cwd name in
  if String.length full < 200 then full else
  let full = String.map (function '/' -> '\\' | c -> c) full in
  let join root parts =
    (* Keep ordinary Win32 trailing-dot and trailing-space aliases equal
       after switching to the literal extended path namespace. *)
    let component part =
      let rec stop n =
        if n=0 then failwith "invalid Windows path component" else
        match part.[n-1] with '.' | ' ' -> stop (n-1) | _ -> n in
      String.sub part 0 (stop (String.length part)) in
    let step stack = function
      | "" | "." -> stack
      | ".." -> (match stack with [] -> [] | _::rest -> rest)
      | part -> component part::stack in
    root ^ String.concat "\\" (List.rev (List.fold_left step [] parts)) in
  match String.split_on_char '\\' full with
  | ""::""::("?"|".")::_ -> full
  | ""::""::server::share::rest -> join ({|\\?\UNC\|} ^ server ^ "\\" ^ share ^ "\\") rest
  | drive::rest when String.length drive=2 && drive.[1]=':' ->
      join ({|\\?\|} ^ drive ^ "\\") rest
  | _ -> full

(* On Windows Sys.file_exists uses the CRT, which may reject a long path
   that the native file API can open. Unix.stat queries the file handle
   and returns the volume and file ID used for input protection. *)
let stat_opt file =
  try Some (Unix.stat file) with
  | Unix.Unix_error ((Unix.ENOENT | Unix.ENOTDIR),_,_) -> None

let file_exists file =
  if Sys.win32 then Option.is_some (stat_opt file) else Sys.file_exists file

let tools =
  lazy (
    let cache = match Sys.getenv_opt "GOCAML_TOOLCHAINS" with
      | Some path -> Some path
      | None -> Option.map (fun dir -> Filename.concat dir "gocaml/toolchains")
                  (Sys.getenv_opt "LOCALAPPDATA") in
    let shared = Option.map (fun dir -> Filename.concat dir "gocaml/toolchains")
                   (Sys.getenv_opt "ProgramFiles") in
    let bins = List.filter_map
        (Option.map (fun dir -> Filename.concat dir "winlibs/mingw64/bin")) [cache;shared] in
    let path = Option.value ~default:"" (Sys.getenv_opt "PATH") in
    let unquote dir =
      let len = String.length dir in
      if len>1 && dir.[0]='"' && dir.[len-1]='"' then String.sub dir 1 (len-2) else dir in
    bins @ List.map unquote (String.split_on_char ';' path))

let tool name =
  if not Sys.win32 then name else
  (* Use explicit executable paths so the caller's working directory never
     implicitly overrides the installed toolchain on Windows. *)
  let exe = name ^ ".exe" in
  match List.find_map (fun dir ->
    if not (absolute dir) then None else
    let candidate = path (Filename.concat dir exe) in
    if file_exists candidate then Some candidate else None) (Lazy.force tools) with
  | Some path -> path
  | None -> failwith (exe ^ " missing (run build.cmd setup or add WinLibs to PATH)")
