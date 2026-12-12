package main

import "compress/gzip"

func main() {
	writer, err := gzip.NewWriterLevel(nil, 99)
	println(writer == nil, err != nil)
}
