package main

import "sort"

func main() {
	xs := []int{20, -1, 3, 2, 5}
	sort.Ints(xs[1:4])
	println(xs[0], xs[1], xs[2], xs[3], xs[4])
}
