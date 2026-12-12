package main

import "fmt"

type Entry struct {
	key   string
	count int
	valid bool
}

func (e Entry) Next(suffix string) Entry {
	e.key += suffix
	e.count++
	e.valid = !e.valid
	return e
}

func (e Entry) Read() (string, int) { return e.key, e.count }

func main() {
	a := Entry{key: "k", count: 4}
	b := a.Next("1").Next("2")
	fmt.Println(a, b, a == b, Entry.Next(a, "3").key)
	fmt.Println(b.Read())
}
