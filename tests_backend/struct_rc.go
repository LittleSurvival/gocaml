package main

import "fmt"

type Text string
type Record struct {
	left, right Text
	n           int16
	ok          bool
}

var saved Record

func copyPair(x Record) (Record, Record) {
	saved = x
	x.left += "!"
	x.n++
	return x, x
}

func suffix(x Text) Record {
	return Record{right: x + "?", left: x, ok: true, n: 32767}
}

func main() {
	s := Text("a")
	a, b := copyPair(suffix(s + s))
	a.left += "A"
	a.left, a.right = a.right, a.left
	fmt.Println(a, b, saved, a == b, saved != a)
	fmt.Println(suffix(s+s).right, b.left)
	a, a.left = b, a.left
	fmt.Println(a)
	b.left, b = a.right, saved
	fmt.Println(b, saved == b)
	copyPair(a)
	_, _ = copyPair(a)
	for i := 0; i < 10000; i++ {
		_, a = copyPair(b)
	}
	fmt.Println(a, b, saved)
}
