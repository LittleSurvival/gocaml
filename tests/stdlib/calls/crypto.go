package main

import "crypto"

func main() {
	println(crypto.SHA256.Size(), crypto.SHA512.Size())
}
