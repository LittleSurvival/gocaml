package main

import "fmt"

type Triplet struct{ x, y, z int }

func mark(n int) int {
	print(n)
	return n
}

func main() {
	x := 90
	a := Triplet{z: mark(1), x: mark(2), y: mark(3)}
	fmt.Println(a, x)
}
