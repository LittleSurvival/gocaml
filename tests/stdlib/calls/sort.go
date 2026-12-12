package main

import "sort"

func main() {
	println(sort.IntsAreSorted([]int{1, 1, 2}), sort.IntsAreSorted([]int{2, 1}))
}
