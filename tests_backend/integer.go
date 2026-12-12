package main

func signed(a int64, b int64, n uint64) {
	println(a/b, a%b, a+b, a-b, a*b)
	println(a<<n, a>>n, uint64(a)>>n)
}

func narrow(a int8, b int8, u uint8, n uint64) {
	println(a/b, a%b, -a, ^a, a&^b)
	println(a<<n, a>>n, u<<n, u>>n)
	println(uint8(a), uint64(a), int32(u), int8(u))
}

func main() {
	signed(-9223372036854775808, -1, 64)
	signed(9223372036854775807, -10, 63)
	signed(-11, 2, 18446744073709551615)
	narrow(-128, -1, 255, 8)
	narrow(127, 2, 251, 7)
	narrow(-3, 2, 128, 256)
}
