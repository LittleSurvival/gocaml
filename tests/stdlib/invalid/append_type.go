package main

import "strings"

func main() {
	words := []string{"one"}
	words = append(words, 2) // ERROR
	println(strings.Join(words, ","))
}
