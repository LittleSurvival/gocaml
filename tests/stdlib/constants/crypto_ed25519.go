package main

import "crypto/ed25519"

func main() {
	println(ed25519.PublicKeySize, ed25519.SignatureSize)
}
