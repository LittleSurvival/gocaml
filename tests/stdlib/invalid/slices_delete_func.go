package main

import "slices"

func empty(s string) bool { return s == "" }

func main() {
	x := slices.DeleteFunc([]int{1}, empty) // ERROR
	println(len(x))
}
