package main

type Flag bool

func main() {
	n := 3
	b := n == 3
	var f Flag = b
	println(f)
}
