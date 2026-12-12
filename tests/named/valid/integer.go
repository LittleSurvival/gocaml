package main

type Distance int
type Offset Distance

const width Distance = 8

func move(x Distance, delta Offset) Distance {
	return x + Distance(delta)
}

func main() {
	d := move(width, -3)
	d++
	d *= 2
	println(d, int(d), Offset(d), d > 9, d == 12, min(12, d), max(d, 13))
}
