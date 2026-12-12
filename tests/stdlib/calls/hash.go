package main

import "hash"
import "hash/fnv" // helper

func main() {
	var h hash.Hash32 = fnv.New32a()
	n, err := h.Write([]byte("hello"))
	println(n, err == nil, h.Sum32())
}
