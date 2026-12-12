package main

import "fmt"

func main() {
	s := []int{1, 2, 3}
	shared := append(s[:1], 7, 8)
	fmt.Println(s, shared)
	grown := append(s, 9, 10)
	grown[1] = 17
	s[0] = 4
	fmt.Println(s, shared, grown, len(grown))
	a := []byte{0, 255}
	b := []bool{true}
	fmt.Println(append(a, 128), append(b, false, true))
}
