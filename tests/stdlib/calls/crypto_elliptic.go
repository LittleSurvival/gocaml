package main

import "crypto/elliptic"

func main() {
	println(elliptic.P256() != nil, elliptic.P384() != nil)
}
