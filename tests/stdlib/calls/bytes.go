package main

import "bytes"

func main() {
	v := []byte("x\x00Y漢")
	println(bytes.IndexByte(v, 0), bytes.Equal(v, []byte("x\x00Y漢")), bytes.Count(v, []byte("")))
	println(string(bytes.ToLower(v)), string(bytes.TrimSpace([]byte(" x "))))
}
