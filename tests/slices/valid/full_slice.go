package main

import "fmt"

func main() {
	a := []int{0, 1, 2, 3, 4}
	i, j, k := 1, 2, 3
	b := a[i:j:k]
	fmt.Println(b, len(b), cap(b))
	b = append(b, 7)
	fmt.Println(a, b)
	b = append(b, 9)
	b[0] = 11
	fmt.Println(a, b)
}
