package main

import "sort"

var threshold int
var called bool

func enough(i int) bool {
	called = true
	return i*i >= threshold
}

func main() {
	threshold = 24
	index := sort.Search(12, enough)
	println(index, called)
	threshold = 145
	println(sort.Search(12, enough))
	called = false
	index = sort.Search(0, enough)
	println(index, called)
}
