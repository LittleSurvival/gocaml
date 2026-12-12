package main

import "crypto/sha1"

func main() {
	h := sha1.New()
	println(h.Size(), h.BlockSize(), len(h.Sum(nil)))
}
