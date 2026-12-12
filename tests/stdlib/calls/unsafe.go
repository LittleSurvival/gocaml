package main

import "unsafe"

func main() {
	var pair struct {
		a byte
		b uint32
	}
	println(unsafe.Sizeof(pair), unsafe.Alignof(pair.b), unsafe.Offsetof(pair.b))
}
