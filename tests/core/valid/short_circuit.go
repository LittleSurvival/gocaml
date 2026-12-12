package main

func trace(n int) bool {
	print(n)
	return n < 3
}

func main() {
	b := trace(1) || trace(2)
	c := trace(5) && trace(6)
	println(b, c, !trace(7) && trace(8) || trace(9))
}
