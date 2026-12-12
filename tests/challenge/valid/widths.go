package main

func main() {
	var i8 int8 = -128
	var u8 byte = 255
	var i16 int16 = -32768
	var u16 uint16 = 65535
	var i32 rune = -2147483648
	var u32 uint32 = 4294967295
	var i64 int64 = -9223372036854775808
	var u64 uint64 = 18446744073709551615
	var ptr uintptr = 2
	println(i8-1, u8+1, i16-1, u16+1, i32-1, u32+1, i64-1, u64+1)
	println(uint64(i8), int64(u32), int8(u64), uint16(i32), uint(ptr)<<63)
	println(i8/-1, i16/-1, i32/-1, i64/-1)
	println(u64/3, u64%3, u64>>63, u64 > 0)
}
