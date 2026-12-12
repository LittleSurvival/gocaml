package main

import "strings"

func main() {
	r := strings.NewReader("a漢")
	a, err := r.ReadByte()
	println(a, err == nil, r.Len())
	b, w, err := r.ReadRune()
	println(b, w, err == nil, r.Len())
	_, err = r.ReadByte()
	println(err != nil, err.Error())
}
