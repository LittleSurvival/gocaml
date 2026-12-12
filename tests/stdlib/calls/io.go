package main

import "io"
import "strings" // helper

func main() {
	println(io.EOF != nil, io.EOF.Error(), io.ErrUnexpectedEOF.Error())
	src := strings.NewReader("abc123")
	buf, err := io.ReadAll(io.LimitReader(src, 3))
	println(string(buf), err == nil, src.Len())
}
