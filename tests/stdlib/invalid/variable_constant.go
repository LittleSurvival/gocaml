package main

import "io"

func main() {
	const e = io.EOF // ERROR
	println(e == nil)
}
