package main

import "fmt"

func main() {
	s := []int{1, 2, 3}
	sum := 0
	for i, x := range s {
		if i == 0 {
			s[1] = 12
			s = s[:1]
		}
		sum += x
	}
	fmt.Println(s, sum)
	b := []byte{1, 4, 9}
	for i := range b {
		b[i] *= 2
	}
	flags := []bool{true, true, false}
	for _, enabled := range flags {
		if enabled {
			sum++
		}
	}
	fmt.Println(sum, b)
}
