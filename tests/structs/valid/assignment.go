package main

import "fmt"

type Pair struct{ left, right int }

func main() {
	a := Pair{7, 9}
	b := a
	a.left, a.right = a.right, a.left
	a.left++
	a.right *= 2
	fmt.Println(a, b)
	b, b.left = a, 100
	fmt.Println(b)
	b.left, b = 55, a
	fmt.Println(b)
}
