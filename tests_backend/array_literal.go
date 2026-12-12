package main

import "fmt"

func trace(n int) int {
	println(n)
	return n
}

func main() {
	for i := 1; i <= 5; i++ {
		a := [6]int{4: trace(i), 1: trace(i + 1), trace(i + 2)}
		fmt.Println(a, a[0], a[3], a[5])
	}
	s := ""
	println(len([1]byte{s[0]}))
}
