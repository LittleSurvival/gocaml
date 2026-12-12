package main

import "unicode"

func main() {
	println(unicode.IsLetter('漢'), unicode.IsUpper('A'), unicode.IsSpace('\t'), unicode.ToLower('Ω'))
}
