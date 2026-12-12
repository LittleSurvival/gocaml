package main

import "crypto/sha512"

func main() {
	h := sha512.New384()
	println(h.Size(), h.BlockSize(), len(h.Sum(nil)))
}
