(* Explicit inputs only. Keep file order within a package and resolve all
   source dependencies before considering the SDK. *)
open Ast
open Diagnostic
module Paths = Set.Make(String)

let order roots packages =
  let by_path = Hashtbl.create 16 in
  List.iter (fun (path,file) ->
    let parts = String.split_on_char '/' path in
    if List.exists (fun p -> List.mem p ["";".";"..";"internal";"vendor"]) parts then
      error file.package.at "unsupported source import path %S" path;
    let rest = Option.value ~default:[] (Hashtbl.find_opt by_path path) in
    Hashtbl.replace by_path path (file::rest)) packages;
  let dependencies files = List.fold_left (fun acc file ->
    List.fold_left (fun acc (_,path) ->
      if Hashtbl.mem by_path path.it then Paths.add path.it acc else acc) acc file.imports)
    Paths.empty files in
  let graph = Hashtbl.create 16 in
  let rec visit path =
    if not (Hashtbl.mem graph path) then (
      let deps = dependencies (Hashtbl.find by_path path) in
      Hashtbl.add graph path deps;
      Paths.iter visit deps) in
  Paths.iter visit (dependencies roots);
  let paths = Hashtbl.to_seq_keys by_path |> List.of_seq |> List.sort String.compare in
  let position path = (List.hd (Hashtbl.find by_path path)).package.at in
  List.iter (fun path ->
    if not (Hashtbl.mem graph path) then error (position path) "unused source package %S" path) paths;
  (* Go initializes the lexicographically first *ready* package. A DFS can
     incorrectly prioritize a dependency of a package that is not ready. *)
  let rec schedule acc done_paths = function
    | [] -> List.rev acc
    | first::_ as pending ->
        let ready p = Paths.subset (Hashtbl.find graph p) done_paths in
        match List.find_opt ready pending with
        | None -> error (position first) "import cycle among source packages %s" (String.concat ", " pending)
        | Some p ->
            let files = List.rev (Hashtbl.find by_path p) in
            schedule ((p,files)::acc) (Paths.add p done_paths) (List.filter ((<>) p) pending) in
  schedule [] Paths.empty paths
