package main

import "compress/lzw"

func main() {
	reader := lzw.NewReader(nil, lzw.LSB, 9)
	println(reader != nil, reader.Close() != nil)
}
