package main

import "crypto/ecdh"

func main() {
	println(ecdh.P256() != nil, ecdh.X25519() != nil)
}
