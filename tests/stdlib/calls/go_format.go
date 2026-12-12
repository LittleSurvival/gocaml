package main

import "go/format"

func main() {
	src, err := format.Source([]byte("package p\nfunc f( ){println(2)}"))
	println(string(src), err == nil)
}
