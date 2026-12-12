package main

type A [2]int
type B [2]int

func main() {
	var a A
	var b B = a
	println(b[0])
}
