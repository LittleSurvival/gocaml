package main

import "strings"

func main() {
	println(strings.ToUpper("a"))
	strings := 1
	println(strings.ToUpper("b")) // ERROR
}
