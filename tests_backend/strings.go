package main

import "fmt"

func side(x int) int {
	fmt.Print("(", x, ")")
	return x
}

func pair(a string, b string) (string, string) {
	return a + b, b + a
}

func main() {
	var zero string
	x, y := pair("字\x00", "\xff")
	println(x, y, len(x), zero == "", zero < x, x < y, y >= x, x != y)
	println(pair(x, zero))
	fmt.Print(1, 2, "", 3, true, "!")
	fmt.Println(side(1), side(2), side(3))
	print(1, 2, false, "3")
	println()
	fmt.Println()
}
