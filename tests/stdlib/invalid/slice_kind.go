package main

import "encoding/hex"

func main() {
	println(hex.EncodeToString("x")) // ERROR
}
