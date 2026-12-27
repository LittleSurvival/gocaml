package main

import "fmt"

type Link struct {
	Item Item
	Next *Link
}

type Item struct {
	Text string
	Flag bool
	N    int
}

func (x Item) Number() int { return x.N }

var global Link
var calls int

func field(s string) *string {
	var x Link
	x.Item.Text = s + "!"
	return &x.Item.Text
}

func mark(p *Link) *Link {
	calls++
	return p
}

func pair(n int) (*int, *int) {
	x := n + 1
	return &n, &x
}

func main() {
	p, q := pair(10)
	*p, *q = *q, *p
	fmt.Println(*p, *q, p != q)
	slot := &p
	old := p
	*slot, *p = q, 42
	fmt.Println(*old, *p, **slot, p == q)

	x := new(Link)
	x.Next = x
	mark(x).Next.Item.N++
	mark(x).Item.N += 9
	fmt.Println(calls, x.Item.N, &x.Item.N == &x.Next.Item.N)
	fmt.Println((&x.Item).Number())
	x.Next = nil
	x.Item.Text = "hello"
	global = *x
	alias := &global.Item
	alias.Text += " world"
	fmt.Println(x, global, *x == global, x.Next, nil, 7)

	v := field("first")
	w := field("second")
	*v += *w
	fmt.Println(*v, *w)
	cell := new(*string)
	*cell = w
	**cell = "changed"
	fmt.Println(*v, *w)

	var a, b *int
	println(a)
	for i := 0; i < 3; i++ {
		if i == 0 {
			a = &i
			continue
		}
		b = &i
	}
	fmt.Println(*a, *b, a == b)
	for i := 0; i < 3; i++ {
		var local Item
		local.N = i
		if i == 0 {
			a = &local.N
		} else {
			b = &local.N
		}
	}
	fmt.Println(*a, *b, a == b)
}
