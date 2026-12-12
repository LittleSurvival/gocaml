package main

const (
	ignored = iota
	a, b    = iota * 3, iota + 5
	c, d
	_ = iota
	e
)

func main() {
	const (
		m = 1 << iota
		n
		p
	)
	const str = "é" + "\x00"
	const length = len(str)
	println(a, b, c, d, e, m, n, p, length, str[0], str[1], str[2])
}
