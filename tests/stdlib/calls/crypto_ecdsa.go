package main

import "crypto/ecdsa"
import "crypto/elliptic" // helper
import "strings"         // helper

func main() {
	_, err := ecdsa.GenerateKey(elliptic.P256(), strings.NewReader(""))
	println(err != nil)
}
