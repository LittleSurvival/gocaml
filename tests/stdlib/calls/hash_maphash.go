package main

import "hash/maphash"

func main() {
	var h maphash.Hash
	println(h.Size(), h.BlockSize())
}
