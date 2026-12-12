package main

import "bytes"

func main() {
	b := bytes.NewBufferString("abc")
	b.Truncate(8)
}
