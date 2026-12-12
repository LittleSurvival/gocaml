package main

import "fmt"

func main() {
	var s []bool
	a := append(s, s...)
	b := make([]bool, 0)
	c := []bool{}
	fmt.Println(s == nil, a == nil, b == nil, c == nil, s, a, b, c)
	fmt.Println(copy(s, s), append(s, true), len(s[:]), cap(s[:]))
	clear(s)
	b = append(b, true, false, false, true)
	b[2] = !b[1]
	copy(b[1:], b)
	fmt.Println(b)
}
