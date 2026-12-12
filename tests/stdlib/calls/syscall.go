package main

import "syscall"

func main() {
	b, err := syscall.ByteSliceFromString("go")
	println(len(b), b[2], err == nil)
	_, err = syscall.ByteSliceFromString("bad\x00input")
	println(err != nil)
}
