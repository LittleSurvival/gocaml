package main

import "strings"

func main() {
	println(strings.Join([]int{1, 2}, ":")) // ERROR
}
