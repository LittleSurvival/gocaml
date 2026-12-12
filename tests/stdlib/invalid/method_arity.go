package main

import "strings"

func main() {
	r := strings.NewReader("x")
	println(r.Len(0)) // ERROR
}
