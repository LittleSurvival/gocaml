package main

import "crypto/subtle"

func main() {
	println(subtle.ConstantTimeByteEq(1, 2), subtle.ConstantTimeCompare([]byte("abc"), []byte("abc")))
	println(subtle.ConstantTimeSelect(1, -41, 22))
}
