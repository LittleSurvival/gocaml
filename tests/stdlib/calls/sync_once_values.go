package main

import "sync"
import "errors" // helper

var loads int
var pairs int

func calculation() (int, error) {
	loads++
	return 40 + loads, errors.New("cached error")
}

func pair() (int, int) {
	pairs++
	return pairs, 10 * pairs
}

func main() {
	closure := sync.OnceValues(calculation)
	both := sync.OnceValues(pair)
	println(loads, pairs)
	first, err := closure()
	second, again := closure()
	println(first, err.Error(), second, again.Error(), loads)
	a, b := both()
	c, d := both()
	println(a, b, c, d, pairs)
}
