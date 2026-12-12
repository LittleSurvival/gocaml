package main

import "fmt"

type Number int16
type List []Number

var saved List

func retain(a List) (List, List) {
	saved = a[1:]
	return saved, a[:2:2]
}

func main() {
	a := List{0, 1, 2, 3, 4, 5}
	b, c := retain(a)
	a, a[1] = List{100}, 20
	fmt.Println(a, b, c, saved)
	grown := append(c, b...)
	b, saved = nil, nil
	c[0]++
	fmt.Println(c, grown)
	copy(grown[2:], grown)
	part := append(grown[1:3], grown[2:5]...)
	clear(part[1:3])
	fmt.Println(part, grown)
	_, _ = retain(grown)
	retain(part)
	for i := 0; i < 10000; i++ {
		_, _ = retain(List{Number(i), 1, 2, 3})
		saved = append(saved, saved...)
	}
	fmt.Println(saved)
}
