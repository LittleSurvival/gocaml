package main

import "fmt"

type Person struct {
	first, last string
	active      bool
}

func rename(p Person, suffix string) Person {
	p.first += suffix
	p.last = p.first + p.last
	return p
}

func main() {
	a := Person{first: "林", last: "小安", active: true}
	b := rename(a, "!")
	c := b
	b.first, b.last = b.last, b.first
	fmt.Println(a, b, c, b == c, c != a, rename(c, "?").last)
}
