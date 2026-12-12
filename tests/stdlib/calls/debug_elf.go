package main

import "debug/elf"

func main() {
	println(elf.EM_X86_64.String(), elf.ELFCLASS64.String())
}
