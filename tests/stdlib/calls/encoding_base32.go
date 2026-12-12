package main

import "encoding/base32"

func main() {
	s := base32.StdEncoding.EncodeToString([]byte("foo"))
	b, err := base32.StdEncoding.DecodeString(s)
	println(s, string(b), err == nil)
}
