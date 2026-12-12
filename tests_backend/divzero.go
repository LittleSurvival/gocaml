package main

func div(x int) int {
	return 42 / x
}

func main() {
	println("before")
	println("unreachable", div(0))
}
