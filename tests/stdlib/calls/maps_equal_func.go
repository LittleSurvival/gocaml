package main

import "maps"

func sameDigit(a, b int) bool { return a%10 == b%10 }

func main() {
	a := map[int]int{1: 21, 2: 32}
	b := map[int]int{1: 11, 2: 42}
	println(maps.EqualFunc(a, b, sameDigit))
	b[2] = 43
	println(maps.EqualFunc(a, b, sameDigit))
	delete(b, 2)
	println(maps.EqualFunc(a, b, sameDigit))
}
