package main

import "encoding/hex"

func main() {
	dst := []byte("......")
	n := hex.Encode(dst[1:5], []byte{0xab, 0x3})
	println(n, string(dst))
}
