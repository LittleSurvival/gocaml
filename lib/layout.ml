(* Go source layout for linux/amd64 and windows/amd64. Do not expose LLVM's private layouts
   (notably the four-word slice) via unsafe.Sizeof or unsafe.Offsetof. *)
open Ir
open Diagnostic

let round n a = (n+a-1)/a*a

let rec size_align at ty =
  match underlying ty with
  | Pointer _ | NamedPtr _ -> 8,8
  | Bool -> 1,1
  | String -> 16,8
  | SliceTy _ -> 24,8
  | Array (n,t) -> let size,align = size_align at t in n*size,align
  | Struct fields ->
      let size,align,_ = layout at fields in size,align
  | Handle name ->
      (match Hashtbl.find_opt (Catalog.get ()).layout name with
       | Some dims -> dims
       | None when name="complex64" -> 8,4
       | None when name="complex128" -> 16,8
       | None when Catalog.is_interface name -> 16,8
       | None when String.starts_with ~prefix:"[]" name -> 24,8
       | None when Catalog.nilable name -> 8,8
       | None -> error at "unsupported Go layout for %s" name)
  | UntypedNil -> error at "cannot measure untyped nil"
  | t -> let n = width t/8 in n,n
and layout at fields =
  let rec add size alignment offsets = function
    | [] -> round size alignment,alignment,offsets
    | (name,t)::rest ->
        let n,a = size_align at t in
        let pos = round size a in
        let pad = if n=0 && pos<>0 && rest=[] then 1 else 0 in
        add (pos+n+pad) (max a alignment) ((name,pos)::offsets) rest in
  add 0 1 [] fields

let offset at ty name =
  match underlying ty with
  | Struct fields ->
      let _,_,offsets = layout at fields in
      (match List.assoc_opt name offsets with
       | Some n when name<>"_" -> n
       | _ -> error at "unknown field %s" name)
  | Handle n ->
      let n = if String.starts_with ~prefix:"*" n then String.sub n 1 (String.length n-1) else n in
      (match Hashtbl.find_opt (Catalog.get ()).offsets (n,name) with
       | Some v -> v
       | _ -> error at "unknown or unsupported field offset %s.%s" n name)
  | _ -> error at "Offsetof requires a struct field"
