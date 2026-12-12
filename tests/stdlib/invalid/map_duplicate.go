package main

import "maps"

func main() {
	m := map[string]int{"dup": 1, "dup": 2} // ERROR
	println(maps.Equal(m, m))
}
