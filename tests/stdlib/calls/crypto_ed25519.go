package main

import "crypto/ed25519"

func main() {
	println(ed25519.Verify(make([]byte, ed25519.PublicKeySize), nil, nil))
}
