package main

import "fmt"

type A struct{ Child *B }
type B struct {
	Parent A
	Value  int
}

func link(v int) *B {
	var b B
	b.Parent.Child = &b
	b.Value = v
	return &b
}

func main() {
	p := link(12)
	q := p.Parent.Child
	q.Value++
	fmt.Println(p.Value, p == q, p.Parent == q.Parent)
	a := &A{Child: p}
	a.Child = nil
	fmt.Println(a, a.Child == nil, nil != q)
	var tail *B
	fmt.Print(tail, " ", nil, " ", new(A), "\n")
}
