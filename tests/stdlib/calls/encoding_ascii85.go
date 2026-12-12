package main

import "encoding/ascii85"

func main() {
	println(ascii85.MaxEncodedLen(0), ascii85.MaxEncodedLen(7))
}
