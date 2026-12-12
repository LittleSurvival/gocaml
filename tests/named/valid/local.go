package main

type T int

func main() {
	x := T(7)
	{
		type T string
		type S = T
		var y S = "ok"
		println(y, len(y), int(x))
	}
	{
		type T uint8
		v := T(x)
		v += 250
		println(v)
	}
	println(x)
}
