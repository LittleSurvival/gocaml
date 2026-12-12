package main

import "fmt"

func main() {
	n := 3
	a := make([]int, n, 2*n)
	b := make([]byte, n)
	c := make([]bool, n+1)
	fmt.Println(len(a), cap(a), len(b), cap(b), len(c), cap(c))
	fmt.Println(a, b, c)
	a[0] = 13
	a[1] = a[0] + 7
	a[0], a[1] = a[1], a[0]
	b[1] = 255
	c[3] = b[1] > 128
	fmt.Println(a, b, c)
}
