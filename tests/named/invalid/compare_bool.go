package main

type Flag bool

func main() {
	var b bool = true
	var f Flag = true
	println(b != f)
}
