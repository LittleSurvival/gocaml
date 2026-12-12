package main

import "crypto/aes"

func main() {
	b, err := aes.NewCipher([]byte("1234567890123456"))
	println(err == nil, b.BlockSize())
}
