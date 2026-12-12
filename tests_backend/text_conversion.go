package main

import "fmt"

type Symbol rune
type Symbols []Symbol
type Bytes []byte
type Text string

func main() {
	var noRunes []rune
	var noBytes []byte
	fmt.Println(string(noRunes) == "", string(noBytes) == "", []byte("") == nil, []rune("") == nil)
	original := "aa\x00\xffé界🌻\xe0\x80\xe2\x82"
	b := []byte(original)
	r := []rune(original)
	keptBytes, keptText := string(b), string(r)
	b[1]++
	r[1]++
	fmt.Println(original == keptBytes, b, r, keptText, string(b[1:4]))
	runes := []rune{-1, 0xd7ff, 0xd800, 0xdfff, 0xe000, 0x10ffff, 0x110000, -2147483648}
	fmt.Println(string(runes), []rune(string(runes)), []byte(string(runes[2:])))
	t := Text("😀")
	symbols := Symbols(t)
	fmt.Println(symbols, Text(symbols))
	out := make(Bytes, 2, 8)
	fmt.Println(copy(out, t))
	out = append(out, t...)
	fmt.Println(out, string(out[2:]))
	out = append(out, "more"...)
	fmt.Println(out)
}
