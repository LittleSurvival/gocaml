package main

func mark(n int) int {
	print(n)
	return n
}

func sum(a, b int) int {
	return a + b
}

func main() {
	a, b := mark(1), mark(2)
	a, b = mark(b), mark(a)
	println(sum(mark(3), mark(4)), mark(5), a, b)
}
