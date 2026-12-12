package main

func main() {
	var n int
	var b bool
	var text string
	println(n, b, text)
	n, k := 3, 4
	{
		n := n * k
		println(n)
	}
	println(n, k)
	n, k = k, n
	println(n, k)
}
