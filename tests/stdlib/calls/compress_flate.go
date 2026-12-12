package main

import "compress/flate"

func main() {
	writer, err := flate.NewWriter(nil, 42)
	println(writer == nil, err != nil)
}
