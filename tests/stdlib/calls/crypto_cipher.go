package main

import "crypto/cipher"
import "crypto/aes" // helper

func main() {
	block, err := aes.NewCipher([]byte("0123456789abcdef"))
	aead, createErr := cipher.NewGCM(block)
	println(err == nil, createErr == nil, aead.NonceSize(), aead.Overhead())
}
