package main

// Exhaust both 8-bit operand spaces, including runtime overflow,
// sign-extending conversions, oversized shifts and MIN / -1.
func main() {
	var digest uint64
	for a := 0; a < 256; a++ {
		for b := 0; b < 256; b++ {
			x, y := int8(a), int8(b)
			u, v := uint8(a), uint8(b)
			if y != 0 {
				digest = digest*31 + uint64(x/y)
				digest = digest*31 + uint64(x%y)
				digest = digest*31 + uint64(u/v)
				digest = digest*31 + uint64(u%v)
			}
			digest = digest*31 + uint64(x<<v) + uint64(x>>v)
			digest = digest*31 + uint64(u<<v) + uint64(u>>v)
			digest = digest*31 + uint64(x*y-x+y) + uint64(u*v-u+v)
			if x < y && u >= v {
				digest ^= uint64(x &^ y)
			}
		}
	}
	println(digest)
	for n := 0; n <= 128; n++ {
		var x int16 = -31712
		var y uint16 = 65531
		var a int32 = -2000000000
		var b uint32 = 4000000000
		println(x<<n, x>>n, y<<n, y>>n, a<<n, a>>n, b<<n, b>>n)
		println(int64(y), uint16(a), uint32(x), int8(b), uintptr(a), uint(b))
	}
}
