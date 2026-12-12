package main

import "sort"

func wrong(i int) int { return i }

func main() {
	println(sort.Search(12, wrong)) // ERROR
}
