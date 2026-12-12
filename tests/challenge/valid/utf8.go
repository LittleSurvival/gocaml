package main

import text "fmt"

func main() {
	s := "台灣\U0001F600\x00"
	for i := 0; i < len(s); i++ {
		text.Print(s[i], " ")
	}
	text.Println()
	text.Println("\x80" > "\x7f", "\x00a" < "\x00b")
	text.Println("\x80" == "\u0080", "\u00ff" == "\xc3\xbf")
}
