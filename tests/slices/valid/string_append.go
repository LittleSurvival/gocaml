package main

import "fmt"

func main() {
	a := make([]byte, 3, 8)
	copy(a, "abc")
	keep := string(a)
	b := append(a[:1], keep...)
	fmt.Println(string(a), string(b), keep)
	copy(b[2:], string(b[:3]))
	fmt.Println(string(b), keep)
	alias := []uint8("🌏")
	codes := []int32(string(alias))
	fmt.Println(alias, codes, string(codes))
}
