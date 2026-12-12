package main

import "strings"

func wrong(x int) int { return x }

func main() {
	println(strings.Map(wrong, "abc")) // ERROR
}
