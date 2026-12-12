package main

type Tiny int8
type Byte uint8

func main() {
	var x Tiny = 127
	var y Byte = 255
	x++
	y++
	println(x, y, -x, ^y, Byte(x), int64(x))
}
