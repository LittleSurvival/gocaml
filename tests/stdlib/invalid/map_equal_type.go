package main

import "maps"

func main() {
	m := map[string]int{"k": 2}
	println(maps.Equal(m, []int{2})) // ERROR
}
