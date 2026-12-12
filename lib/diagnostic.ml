type loc = { file : string; line : int; column : int }
exception Error of loc * string
let error loc fmt = Printf.ksprintf (fun s -> raise (Error (loc,s))) fmt
let format loc message = Printf.sprintf "%s:%d:%d: error: %s" loc.file loc.line loc.column message
