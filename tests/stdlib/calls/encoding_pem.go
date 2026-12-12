package main

import "encoding/pem"

func main() {
	block, rest := pem.Decode([]byte("unchanged"))
	println(block == nil, string(rest))
}
