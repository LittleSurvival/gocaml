package main

import "encoding/hex"

func main() {
	s := hex.EncodeToString([]byte("a\x00b漢"))
	data, err := hex.DecodeString(s)
	println(s, string(data), err == nil)
	data, err = hex.DecodeString("ff0")
	println(len(data), err != nil)
}
