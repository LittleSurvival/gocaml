package main

import "slices"

var compared bool

func descending(a, b int) int {
	compared = true
	if a < b {
		return 1
	}
	if a > b {
		return -1
	}
	return 0
}

func main() {
	x := []int{3, -2, 9, 1, 3}
	alias := x
	slices.SortFunc(x, descending)
	println(compared, alias[0], alias[1], alias[2], alias[3], alias[4])
}
