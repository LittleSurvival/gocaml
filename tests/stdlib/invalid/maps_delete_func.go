package main

import "maps"

func odd(k int) bool { return k%2 != 0 }

func main() {
	maps.DeleteFunc(map[int]int{1: 2}, odd) // ERROR
}
