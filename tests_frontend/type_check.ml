(* One independent package per line. A compiler bug must fail the entire test,
   not count as an ordinary source rejection. *)
let check file =
  let program = Sema.compile ~executable:false [file] |> Erase.program in
  Verify.check program

let () =
  let rec loop () =
    match In_channel.input_line stdin with
    | None -> ()
    | Some source ->
        let file = match Parser.parse "case.go" source with
          | file -> file
          | exception Diagnostic.Error (loc,msg) ->
              prerr_endline source; failwith (Diagnostic.format loc msg)
        in
        (match check file with
         | () -> print_endline "ok"
         | exception Diagnostic.Error (loc,msg) ->
             print_endline (String.escaped (Diagnostic.format loc msg))
         | exception exn -> prerr_endline source; raise exn);
        loop ()
  in
  loop ()
