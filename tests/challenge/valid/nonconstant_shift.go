package main

func main() {
	n := uint(8)
	var small uint8 = 1 << n
	var big uint64 = 0x80 << n
	var neg int8 = -1 >> n
	println(small, big, neg, uint16(1<<n))
}
