package main

import "index/suffixarray"

func main() {
	idx := suffixarray.New([]byte("banana"))
	println(string(idx.Bytes()))
}
