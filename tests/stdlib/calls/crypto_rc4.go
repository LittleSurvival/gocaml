package main

import "crypto/rc4"

func main() {
	c, err := rc4.NewCipher([]byte("seed"))
	println(err == nil, c != nil)
}
