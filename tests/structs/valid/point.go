package main

import "fmt"

type Point struct {
	X, Y    int
	Visible bool
}

func main() {
	var origin Point
	a := Point{1, 2, true}
	b := Point{Y: 7, X: 2}
	c := Point{}
	fmt.Println(origin, a, b, c)
	fmt.Println(a.X, b.Y, b.Visible, a != b, origin == c)
}
