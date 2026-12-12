package main

var a = twice()
var b = c + 1
var c = 4

func twice() int { return b * 2 }

func reset() int {
	a = b
	b = c
	return c
}

func main() {
	println(a, b, c)
	println(reset())
	println(a, b, c)
}
