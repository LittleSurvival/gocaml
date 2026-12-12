package main

import "bytes"

func main() {
	b := bytes.NewBufferString("hello")
	view := b.Bytes()
	view[0] = 'H'
	println(string(view), b.String())
}
