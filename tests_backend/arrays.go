package main

import "fmt"

var global = [5]uint16{0: 8, 4: 65535, 2: 3}

func bump(x [5]uint16, n int) [5]uint16 {
	x[n]++
	return x
}

func mix(x [5]uint16, y [5]uint16) ([5]uint16, [5]uint16) {
	x[3], y[1] = y[4], x[0]
	return y, x
}

func main() {
	a := global
	b := bump(a, 4)
	fmt.Println(global, a, b, a == global, b != global, b == a)
	a, b = mix(a, b)
	fmt.Println(a, b)
	a[0], a[1], a[4] = a[4], a[0], a[1]
	a[1] <<= 3
	a[2] &^= 1
	fmt.Print(a, b, "\n")
	i := 1
	i, a[i] = 3, 9
	fmt.Println(i, a)
	a, a[i] = b, 5
	fmt.Println(a, b)
	var empty [0]int
	flags := [...]bool{3: true, 1: true}
	other := flags
	other[0] = !flags[0]
	fmt.Println(flags, other, flags == other, flags != other, empty, empty == empty)

	// Force dynamic indexing of returned arrays inside a long loop.
	// An alloca in the loop body would grow the stack at -O0.
	var sum uint64
	for j := 0; j < 1000000; j++ {
		sum += uint64(bump(global, j%5)[j%5])
	}
	println(sum)
}
