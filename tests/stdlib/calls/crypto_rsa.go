package main

import "crypto/rsa"
import "strings" // helper

func main() {
	_, err := rsa.GenerateKey(strings.NewReader(""), 1024)
	println(err != nil)
}
