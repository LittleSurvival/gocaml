package main

import "maps"

func main() {
	m := make(map[string]int)
	alias := m
	alias["x"] = 3
	n, ok := m["x"]
	println(n, ok, maps.Equal(m, map[string]int{"x": 3}))
	delete(m, "x")
	println(len(alias), alias["x"])
	alias["y"] = -1
	clear(m)
	println(len(m), len(alias), maps.Equal(m, map[string]int{}))
}
