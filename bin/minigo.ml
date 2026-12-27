type action = Build | Debug | Parse_only | Type_only

let usage () =
  failwith "usage: minigo [--debug | --parse-only | --type-only] file.go"

let option = function
  | "--debug" -> Debug
  | "--parse-only" -> Parse_only
  | "--type-only" -> Type_only
  | _ -> usage ()

let arguments () =
  let flag = String.starts_with ~prefix:"-" in
  let action,file = match Array.to_list Sys.argv with
    | [_;file] -> Build,file
    | [_;arg;file] when flag arg -> option arg,file
    | [_;file;arg] -> option arg,file
    | _ -> usage () in
  if flag file || not (String.ends_with ~suffix:".go" file) then usage ();
  action,file

let format (loc:Diagnostic.loc) message =
  Printf.sprintf "%s:%d:%d:\n%s" loc.file loc.line loc.column message

let compile () =
  let action,file = arguments () in
  let inputs = Hashtbl.create 1 in
  match Driver.parse ~signed_literals:true inputs file with
  | Error diagnostics ->
      List.iter (fun (at,msg) -> prerr_endline (format at msg)) diagnostics;
      exit 1
  | Ok _ when action=Parse_only -> ()
  | Ok tree ->
      let program = Sema.compile ~executable:true [tree] in
      if action<>Type_only then (
        let program = Erase.program program in
        Verify.check program;
        (* A nearby GoCaml SDK must not silently introduce extra link inputs. *)
        if Ir.needs_std program then
          Diagnostic.error tree.package.at "this program needs the SDK. Compile it with gocaml";
        let out = Filename.chop_suffix file ".go" ^ ".s" in
        Driver.emit ~debug:(action=Debug) ~mode:Driver.Assembly ~optimize:false ~out inputs program)

let () = Driver.protect ~name:"minigo" ~format compile
