package main

import "io"

func main() {
	println(io.ReadAll(12)) // ERROR
}
