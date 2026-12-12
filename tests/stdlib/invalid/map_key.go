package main

import "maps"

func main() {
	m := make(map[string]int)
	m[42] = 1 // ERROR
	println(maps.Equal(m, m))
}
