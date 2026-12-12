package main

func side(x int) int {
	println(x)
	return x
}

func main() {
	var a [2]int
	a[side(2)], a[side(1)] = side(3), side(4)
	println(a[1])
}
