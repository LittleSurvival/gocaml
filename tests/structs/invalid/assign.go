package main

type Left struct{ x int }
type Right struct{ x int }

func main() {
	var a Left
	var b Right = a
	println(b.x)
}
