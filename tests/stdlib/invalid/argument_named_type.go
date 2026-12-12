package main

import "strings"

func main() {
	type Label string
	var s Label = "name"
	println(strings.ToUpper(s)) // ERROR
}
