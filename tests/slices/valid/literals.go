package main

import "fmt"

func main() {
	a := []int{4, 3: 19, 21}
	b := []byte{255, 0, 1, 'g'}
	c := []bool{true, 3: true}
	fmt.Println(a, len(a), cap(a), b, c)
	a[2]++
	b[0] += 2
	c[1] = !c[1]
	fmt.Println(a[2], b[0], c[1])
}
