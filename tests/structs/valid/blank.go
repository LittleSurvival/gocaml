package main

import "fmt"

type Entry struct {
	name string
	_    int
	flag bool
	_    string
}

func mark(i int) int       { print(i); return i }
func text(s string) string { print(s); return "ignored:" + s }

func main() {
	a := Entry{"go", mark(1), true, text("a")}
	b := Entry{"go", mark(2), true, text("b")}
	c := Entry{name: "go", flag: true}
	fmt.Println(a.name, a.flag, a == b, b == c)
}
