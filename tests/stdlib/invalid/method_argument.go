package main

import "strings"

func main() {
	r := strings.NewReader("x")
	r.Reset(1) // ERROR
}
