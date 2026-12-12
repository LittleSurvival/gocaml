package main

type N int
type A [2]N

func main() {
	var a A
	var b [2]int = a
	println(b[0])
}
