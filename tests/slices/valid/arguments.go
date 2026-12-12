package main

import "fmt"

func tail(s []int) []int {
	s[0] = 11
	return s[1:]
}

func main() {
	a := []int{1, 2, 3}
	b := tail(a)
	b[0] = 19
	fmt.Println(a, b, len(a), len(b))
}
