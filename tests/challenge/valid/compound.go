package main

func main() {
	x := 19
	x *= 7
	x /= 2
	x %= 17
	x |= 4
	x ^= 2
	x &^= 8
	x <<= 3
	x >>= 1
	x &= 31
	x--
	y := "hi"
	y += "!"
	println(x, y)
}
