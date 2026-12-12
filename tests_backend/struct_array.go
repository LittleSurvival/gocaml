package main

import "fmt"

type limits struct {
	lo, hi uint8
}

var table = [16]limits{
	0: limits{0x80, 0xbf},
	1: limits{0xa0, 0xbf},
	4: limits{0x80, 0x8f},
}

type row struct {
	active bool
	value  int64
	_      uint8
	code   int16
}

func modify(v [3]row, i int) [3]row {
	v[i] = row{true, -31, 33, 21}
	return v
}

func index(x int) int {
	println(x)
	return x
}

func main() {
	b := uint8(0x41)
	pair := table[b>>4]
	println(pair.lo, pair.hi, table[2].hi)
	row1 := row{true, 12, 9, -5}
	var a [3]row
	a[0], a[2] = row1, row{false, 99, 8, 6}
	same := a
	same[0] = row{true, 12, 50, -5}
	fmt.Println(a, same == a)
	next := modify(a, 1)
	fmt.Println(a != next, next, modify(next, 2)[2].code)
	next[index(2)], next[index(0)] = next[0], next[2]
	fmt.Println(next)
	for i, item := range a {
		println(i, item.active, item.value, item.code)
	}
	var empty [0]row
	var blank [3]struct{}
	fmt.Println(empty == empty, blank == blank, empty, blank)
	for i := range 2000 {
		if modify(a, i%3) == a {
			panic("copy lost")
		}
	}
}
