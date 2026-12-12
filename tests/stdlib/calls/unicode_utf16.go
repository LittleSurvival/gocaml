package main

import "unicode/utf16"

func main() {
	a, b := utf16.EncodeRune('🦊')
	println(a, b, utf16.IsSurrogate(a), utf16.DecodeRune(a, b))
	println(utf16.DecodeRune(0, 0))
}
