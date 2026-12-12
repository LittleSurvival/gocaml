package main

type Number int

func source(n int) Number {
	print(n)
	return Number(n)
}

func pair() (Number, Number) {
	print("P")
	return 4, 5
}

func (n Number) Join(x, y Number) Number {
	print("J")
	return n*100 + x*10 + y
}

func main() {
	println(source(1).Join(source(2), source(3)))
	println(source(6).Join(pair()))
	println(Number.Join(source(7), source(8), source(9)))
}
