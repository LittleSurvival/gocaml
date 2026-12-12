package main

import "encoding"
import "time" // helper

func main() {
	var tm encoding.TextMarshaler = time.Unix(0, 0).UTC()
	text, err := tm.MarshalText()
	println(string(text), err == nil)
}
