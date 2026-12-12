package main

import "maps"

func discard(k, v int) bool { return k < 0 || v%2 == 0 }

func main() {
	m := map[int]int{-1: 7, 1: 4, 2: 9, 3: 5}
	alias := m
	maps.DeleteFunc(m, discard)
	println(len(alias), alias[-1], alias[1], alias[2], alias[3])
}
