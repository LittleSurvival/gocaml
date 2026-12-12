package main

import "fmt"

type Block [3]int32

var global Block
var whole = global[:]

func escape(arg Block) []int32 {
	shared := arg[1:]
	arg[1]++
	return shared
}

func result() (arr Block, s []int32) {
	s = arr[:2]
	arr = Block{3, 4, 5}
	return
}

func main() {
	global = Block{1, 2, 3}
	whole[2] = 4
	fmt.Println(global, whole, escape(global))
	a, s := result()
	a[0]++
	fmt.Println(a, s)
	var old, recent []int32
	for i := 0; i < 10000; i++ {
		b := Block{int32(i)}
		old, recent = recent, b[:]
		b[2] = 7
	}
	fmt.Println(old, recent)
	for b, i := [1]int32{}, 0; i < 3; i++ {
		b[0]++
		if i == 0 {
			old = b[:]
			continue
		}
		recent = b[:]
	}
	fmt.Println(old, recent)
	var zero [0]bool
	fmt.Println(zero[:] == nil)
}
