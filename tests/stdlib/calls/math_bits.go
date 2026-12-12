package main

import "math/bits"

func main() {
	println(bits.RotateLeft8(129, 1), bits.OnesCount32(0xf0f0), bits.Len64(1<<63))
	a, b := bits.Add64(18446744073709551615, 3, 0)
	println(a, b)
	println(bits.Mul64(1<<63, 4))
}
