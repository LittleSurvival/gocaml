package main

type Count int
type Mask uint8

func (n Count) Step() Count { return n - 1 }
func (m Mask) Step() Mask   { return m + 1 }
func Step(n int) int        { return n * 2 }

func (n Count) Sum() Count {
	if n == 0 {
		return 0
	}
	return n + n.Step().Sum()
}

func main() {
	println(Count(5).Sum(), Mask(255).Step(), Step(4))
	println(Count.Step(9), Mask.Step(9))
}
