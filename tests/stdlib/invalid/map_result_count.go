package main

import "maps"

func main() {
	m := maps.Clone(map[string]int{"k": 2})
	a, b, c := m["k"] // ERROR
	println(a, b, c)
}
