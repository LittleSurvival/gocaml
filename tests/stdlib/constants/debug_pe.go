package main

import "debug/pe"

func main() {
	println(pe.IMAGE_FILE_MACHINE_AMD64, pe.IMAGE_FILE_MACHINE_I386)
}
