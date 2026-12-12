package main

import "maps"

func main() {
	m := map[string]int{"a": 1}
	delete(m, 0) // ERROR
	println(maps.Equal(m, m))
}
