package main

import "debug/dwarf"

func main() {
	println(dwarf.TagArrayType.String(), dwarf.AttrName.String())
}
