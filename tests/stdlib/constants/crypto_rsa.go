package main

import "crypto/rsa"

func main() {
	println(rsa.PSSSaltLengthAuto, rsa.PSSSaltLengthEqualsHash)
}
