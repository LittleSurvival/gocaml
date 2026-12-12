package main

import "crypto/des"

func main() {
	b, err := des.NewCipher([]byte("12345678"))
	println(err == nil, b.BlockSize())
}
