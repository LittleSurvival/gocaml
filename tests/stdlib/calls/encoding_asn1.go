package main

import "encoding/asn1"

func main() {
	b, err := asn1.Marshal(42)
	println(err == nil, len(b), b[0], b[2])
}
