package main

type Number int

func (Number) Get() int { return 1 }

func main() {
	type Number int
	println(Number(2).Get())
}
