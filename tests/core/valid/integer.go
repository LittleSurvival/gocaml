package main

func main() {
	x := -9223372036854775808
	y := -1
	println(x/y, x%y, x+y)
	n := 65
	println(x>>n, y<<n)
	println(-7/3, -7%3, 7%-3, 7&^3, ^7)
}
