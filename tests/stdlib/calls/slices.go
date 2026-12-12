package main

import "slices"

func main() {
	a := []int{4, 1, 2}
	slices.Sort(a)
	println(slices.Equal(a, []int{1, 2, 4}), slices.Contains(a, 2), slices.Contains(a, 3))
}
