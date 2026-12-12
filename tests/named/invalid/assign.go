package main

type A int
type B int

func main() {
	var a A = 1
	var b B = a
	println(b)
}
