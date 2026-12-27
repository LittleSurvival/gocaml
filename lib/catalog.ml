(* The catalog is built from the target standard library, independently of
   all user programs. Read it lazily so the core compiler needs no SDK. *)
open Diagnostic
open Ir

type prototype = { params : string list; results : string list; variadic : bool }
type definition = { identity : int; base : string; alias : string }
type catalog = {
  packages : (string,string) Hashtbl.t;
  types : (string,definition) Hashtbl.t;
  constants : (string,string * string) Hashtbl.t;
  variables : (string,string) Hashtbl.t;
  functions : (string,prototype) Hashtbl.t;
  methods : (string * string,prototype) Hashtbl.t;
  fields : (string * string,string) Hashtbl.t;
  layout : (string,int * int) Hashtbl.t;
  offsets : (string * string,int) Hashtbl.t;
  implements : (string * string,unit) Hashtbl.t;
}

let directory () =
  let dir = match Sys.getenv_opt "GOCAML_STDLIB" with
    | Some path -> path
    | None ->
        let exe = Unix.realpath (Target.path Sys.executable_name) in
        Filename.concat (Filename.dirname exe) "_stdlib" in
  Target.path dir
let archive () = Filename.concat (directory ()) "libgocamlstd.a"
let manifest () = Filename.concat (directory ()) "catalog.tsv"
let split = function "" -> [] | s -> String.split_on_char '|' s

(* GOOS and GOARCH are ordinary hex-encoded string constants in every
   generated catalog. Reject a mismatched SDK even for --check. *)
let check_target constants =
  let matches key value =
    let encoded = Buffer.create 16 in
    String.iter (fun c -> Printf.bprintf encoded "%02x" (Char.code c)) value;
    Hashtbl.find_opt constants key = Some ("string",Buffer.contents encoded) in
  if not (matches "runtime.GOOS" Target.os && matches "runtime.GOARCH" Target.arch) then
    failwith (Printf.sprintf "incompatible SDK target in %s (expected %s, run %s)"
      (manifest ()) Target.name Target.build_sdk)

let read_catalog () =
  let t = { packages=Hashtbl.create 180; types=Hashtbl.create 2048;
            constants=Hashtbl.create 4096; variables=Hashtbl.create 1000;
            functions=Hashtbl.create 2048; methods=Hashtbl.create 8192;
            fields=Hashtbl.create 2048; implements=Hashtbl.create 8192;
            layout=Hashtbl.create 1024; offsets=Hashtbl.create 2048 } in
  let prototype p r v = {params=split p; results=split r; variadic=(v="1")} in
  let row line =
    match String.split_on_char '\t' line with
    | ["P";path;name] -> Hashtbl.add t.packages path name
    | ["T";name;base;alias] ->
        let identity = -1 - Hashtbl.length t.types in
        Hashtbl.add t.types name {identity;base;alias}
    | ["C";key;ty;value] -> Hashtbl.add t.constants key (ty,value)
    | ["V";key;ty] -> Hashtbl.add t.variables key ty
    | ["F";key;p;r;v] -> Hashtbl.add t.functions key (prototype p r v)
    | ["M";ty;name;p;r;v] -> Hashtbl.add t.methods (ty,name) (prototype p r v)
    | ["D";ty;name;ft] -> Hashtbl.add t.fields (ty,name) ft
    | ["A";name;size;align] -> Hashtbl.add t.layout name (int_of_string size,int_of_string align)
    | ["O";ty;name;offset] -> Hashtbl.add t.offsets (ty,name) (int_of_string offset)
    | ["I";ty;iface] -> Hashtbl.add t.implements (ty,iface) ()
    | _ -> failwith "unrecognized entry" in
  let read path = In_channel.with_open_bin path (fun ch ->
    let rec lines n =
      match In_channel.input_line ch with
      | None -> ()
      | Some line ->
          (try row line with Failure _ ->
            failwith (Printf.sprintf "%s:%d: malformed Go standard library catalog entry" path n));
          lines (n+1) in
    lines 1) in
  if Target.file_exists (manifest ()) then (
    read (manifest ());
    let extra = Filename.concat (directory ()) "catalog-cgo.tsv" in
    if Sys.getenv_opt "CGO_ENABLED"=Some "1" && Target.file_exists extra then read extra;
    check_target t.constants);
  t

let data = lazy (read_catalog ())
let get () = Lazy.force data
let package at path =
  if path="fmt" then "fmt" else
  match Hashtbl.find_opt (get ()).packages path with
  | Some id -> id
  | None when not (Target.file_exists (manifest ())) ->
      error at "standard library unavailable for %S (run %s)" path Target.build_sdk
  | None -> error at "unsupported or inaccessible import %S" path

let is_interface n =
  n="any" || n="error" ||
  match Hashtbl.find_opt (get ()).types n with
  | Some {base="interface";_} -> true
  | _ -> false

let nilable name =
  List.exists (fun prefix -> String.starts_with ~prefix name)
    ["*";"[]";"map[";"chan ";"<-chan ";"chan<- ";"func("] || is_interface name ||
  match Hashtbl.find_opt (get ()).types name with
  | Some {base;_} -> List.mem base ["func";"map";"chan";"slice";"pointer"] ||
                     String.starts_with ~prefix:"map[" base || String.starts_with ~prefix:"[]" base
  | _ -> false

let rec typename = function
  | Defined (_,name,_) | Handle name -> name
  | Pointer t -> "*" ^ typename t
  | NamedPtr (_,name) -> "*" ^ name
  | SliceTy elem -> "[]" ^ typename elem
  | Array (n,elem) -> Printf.sprintf "[%d]%s" n (typename elem)
  | Int -> "int" | Uint -> "uint" | Uintptr -> "uintptr" | Bool -> "bool"
  | Int8 -> "int8" | Uint8 -> "uint8" | Int16 -> "int16" | Uint16 -> "uint16"
  | Int32 -> "int32" | Uint32 -> "uint32" | Int64 -> "int64" | Uint64 -> "uint64"
  | Float32 -> "float32" | Float64 -> "float64" | String -> "string"
  | Struct _ -> "struct" | UntypedNil -> "untyped nil"

let builtin = function
  | "int" -> Some Int | "uint" -> Some Uint | "uintptr" -> Some Uintptr
  | "int8" -> Some Int8 | "uint8" | "byte" -> Some Uint8
  | "int16" -> Some Int16 | "uint16" -> Some Uint16
  | "int32" | "rune" -> Some Int32 | "uint32" -> Some Uint32
  | "int64" -> Some Int64 | "uint64" -> Some Uint64
  | "float32" -> Some Float32 | "float64" -> Some Float64
  | "string" -> Some String | "bool" -> Some Bool
  | _ -> None

let rec resolve at name =
  let primitive_collection s =
    match String.index_opt s ']' with
    | Some i when String.starts_with ~prefix:"[" s ->
        let elem = String.sub s (i+1) (String.length s-i-1) in
        (match builtin elem with
         | Some ty when integer ty || ty=Bool ->
             if i=1 then Some (SliceTy ty) else
             (match int_of_string_opt (String.sub s 1 (i-1)) with
              | Some n when n>=0 && n<=4096 -> Some (Array(n,ty))
              | _ -> None)
         | _ -> None)
    | _ -> None in
  let basic s = match builtin s with Some t -> Some t | None -> primitive_collection s in
  match basic name with
  | Some t -> t
  | None ->
    match Hashtbl.find_opt (get ()).types name with
    | Some {alias;_} when alias<>"" && alias<>name -> resolve at alias
    | Some {base;identity;_} ->
        (match basic base with
         | Some t -> Defined(identity,name,t)
         | None -> Handle name)
    | None when List.mem name ["error";"any";"complex64";"complex128"] -> Handle name
    | None when name="interface{}" -> Handle "any"
    | None when Hashtbl.fold (fun _ v found -> found || v=name) (get ()).variables false ->
        Handle name
    | None when String.starts_with ~prefix:"*" name || String.starts_with ~prefix:"[" name ||
                String.starts_with ~prefix:"map[" name || String.starts_with ~prefix:"func(" name ||
                String.starts_with ~prefix:"chan" name || String.starts_with ~prefix:"<-chan " name ->
        Handle name
    | None -> error at "unsupported standard library type %s" name

let source_type at name =
  if not (Hashtbl.mem (get ()).types name) then error at "undefined type %s" name;
  resolve at name

let implements ty name =
  name="any" || name="interface{}" ||
  Hashtbl.mem (get ()).implements (typename ty,name)

let underlying_name ty =
  let name = typename ty in
  match Hashtbl.find_opt (get ()).types name with
  | Some {base;_} -> base
  | None -> name

type collection = Map of string * string | Slice of string

let collection = function
  | Handle _ as ty ->
      let s = underlying_name ty in
      let tail i = String.sub s i (String.length s-i) in
      if String.starts_with ~prefix:"[]" s then Some (Slice (tail 2))
      else if String.starts_with ~prefix:"map[" s then (
        match String.index_opt s ']' with
        | Some i when i>4 && not (String.contains (String.sub s 4 (i-4)) '[') ->
            Some (Map (String.sub s 4 (i-4),tail (i+1)))
        | _ -> None)
      else None
  | _ -> None
