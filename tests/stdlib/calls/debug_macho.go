package main

import "debug/macho"

func main() {
	println(macho.CpuAmd64.String(), macho.TypeExec.String())
}
