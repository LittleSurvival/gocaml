package main

import "crypto/hmac"

func main() {
	println(hmac.Equal([]byte("same"), []byte("same")), hmac.Equal([]byte("a"), []byte("ab")))
}
