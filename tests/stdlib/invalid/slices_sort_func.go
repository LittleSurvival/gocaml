package main

import "slices"

func less(a, b int) bool { return a < b }

func main() {
	slices.SortFunc([]int{3, 1}, less) // ERROR
}
