package main

import "compress/zlib"

func main() {
	writer, err := zlib.NewWriterLevel(nil, 99)
	println(writer == nil, err != nil)
}
