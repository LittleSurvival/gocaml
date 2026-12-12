package main

import "sync"

var calls int

func calculation() int {
	calls++
	return 40 + calls
}

func main() {
	closure := sync.OnceValue(calculation)
	println(calls)
	first := closure()
	second := closure()
	println(first, second, calls)
}
