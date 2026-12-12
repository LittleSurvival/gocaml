package main

import "crypto/hmac"
import "crypto/sha256" // helper
import "encoding/hex"  // helper

func main() {
	h := hmac.New(sha256.New, []byte("key"))
	n, err := h.Write([]byte("The quick brown fox jumps over the lazy dog"))
	tag := h.Sum(nil)
	println(n, err == nil, len(tag), hex.EncodeToString(tag))
	h.Reset()
	println(hmac.Equal(tag, h.Sum(nil)))
}
