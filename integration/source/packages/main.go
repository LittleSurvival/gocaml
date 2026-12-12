package main

import right "example.org/b"
import left "example.org/a"
import "example.org/shared"

var total = start()

func start() int {
	println("main variables", shared.Read())
	return left.Score() + right.Score()
}

func init() { println("main init") }

func main() {
	println(left.Score(), right.Score(), total, shared.Read(), shared.Offset)
}
