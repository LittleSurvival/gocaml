package main

import "crypto/rand"
import "bytes"    // helper
import "math/big" // helper

func main() {
	n, err := rand.Int(bytes.NewReader([]byte{5}), big.NewInt(16))
	println(err == nil, n.Int64())
}
