package main

import "crypto/hmac"
import "crypto/sha256" // helper

func main() {
	h := hmac.New(sha256.New(), []byte("key")) // ERROR
	println(h.Size())
}
