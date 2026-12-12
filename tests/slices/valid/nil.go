package main

import "fmt"

func main() {
	var a []int
	var b []byte
	var c []bool
	fmt.Println(a, b, c)
	fmt.Println(a == nil, nil == b, c != nil, len(a), cap(b), len(c))
	d := []int{}
	e := make([]byte, 0)
	f := make([]bool, 0, 0)
	fmt.Println(d == nil, e == nil, f == nil, d, e, f)
	a = append(a, 7)
	fmt.Println(a == nil, len(a), a[0])
	a = nil
	fmt.Println(a == nil, cap(a), len(a))
}
