package main

import "hash/fnv"

func main() {
	h := fnv.New32a()
	n, err := h.Write([]byte("abc"))
	println(n, err == nil, h.Sum32())
}
