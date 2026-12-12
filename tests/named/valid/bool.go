package main

type Enabled bool
type Count int

func less(a, b Count) Enabled { return a < b }

func main() {
	x, y := Count(3), Count(7)
	var p Enabled = x == y
	q := less(x, y)
	var b bool = q == !p
	println(p, q, b, bool(q), p || q, !q, q && true)
	if q {
		println("yes")
	}
}
