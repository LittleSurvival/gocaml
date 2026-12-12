package main

import "fmt"

func main() {
	a := []int{1, 2, 3, 4, 5}
	n := copy(a[1:], a)
	fmt.Println(n, a)
	n = copy(a, a[2:])
	fmt.Println(n, a)
	clear(a[1:4])
	fmt.Println(a)
	var empty []int
	clear(empty)
	fmt.Println(copy(empty, a), copy(a, empty), empty == nil)
	b := []byte{0, 255, 1}
	dst := make([]byte, 4)
	copy(dst, b)
	clear(b)
	flags := []bool{true, false, true}
	clear(flags[2:])
	fmt.Println(dst, b, flags)
}
