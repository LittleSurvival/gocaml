package main

import "go/types"

func main() {
	println(types.NewPackage("example.org/a", "a").Name())
}
