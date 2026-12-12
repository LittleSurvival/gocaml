package main

import "bytes"

func main() {
	source := []byte("prefix-data")
	tail := bytes.TrimPrefix(source, []byte("prefix-"))
	tail[0] = 'D'
	println(string(source), string(tail))
	a, b, ok := bytes.Cut(source, []byte("-"))
	a[0], b[3] = 'P', '!'
	println(ok, string(source), string(a), string(b))
}
