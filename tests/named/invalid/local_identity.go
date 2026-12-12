package main

type T int

func main() {
	x := T(1)
	{
		type T int
		x = T(1)
	}
	println(x)
}
