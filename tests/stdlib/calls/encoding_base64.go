package main

import "encoding/base64"

func main() {
	s := base64.RawURLEncoding.EncodeToString([]byte{255, 254, 0, 7})
	b, err := base64.RawURLEncoding.DecodeString(s)
	println(s, len(b), b[0], b[3], err == nil)
}
