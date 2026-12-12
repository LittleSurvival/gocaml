package main

import "maps"

func compare(a, b int) int { return a - b }

func main() {
	m := map[int]int{1: 2}
	println(maps.EqualFunc(m, m, compare)) // ERROR
}
