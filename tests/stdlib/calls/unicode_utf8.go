package main

import u8 "unicode/utf8"

func main() {
	println(u8.ValidString("\xff漢"), u8.RuneCountInString("a漢🦊"))
	println(u8.DecodeRuneInString("🦊a"))
	println(u8.DecodeLastRune([]byte("\xff")))
}
