package main

import "crypto/sha256"

func main() {
	h := sha256.New()
	n, err := h.Write([]byte("abc"))
	b := h.Sum(nil)
	println(n, err == nil, len(b), b[0], b[len(b)-1])
}
