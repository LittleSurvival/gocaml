package main

import "fmt"

func main() {
	a := []int{1, 2, 3, 4, 5}
	b := append(a[:1], a[:4]...)
	fmt.Println(a, b)
	c := append(a, a...)
	c[0] = 9
	fmt.Println(a, c, len(c))
	var empty []int
	fmt.Println(append(empty, empty...) == nil)
}
