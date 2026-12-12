package main

import "fmt"

func main() {
	a := make([]int, 2, 6)
	a[1] = 7
	b := a[1:5]
	b[0] = 12
	b[3] = 17
	c := b[:2]
	d := c[1:]
	fmt.Println(a, b, c, d)
	fmt.Println(len(b), cap(b), len(c), cap(c), len(d), cap(d))
	fmt.Println(d[:cap(d)], a[:cap(a)], a[:0] == nil)
}
