package main

import "maps"

func main() {
	m := make(map[string]int)
	m["key"] = "wrong" // ERROR
	println(maps.Equal(m, m))
}
