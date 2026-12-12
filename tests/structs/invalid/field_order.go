package main

func main() {
	var a struct{ x, y int }
	var b struct{ y, x int }
	println(a == b)
}
