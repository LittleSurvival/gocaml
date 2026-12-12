package main

import "hash/crc64"

func main() {
	t := crc64.MakeTable(crc64.ECMA)
	println(crc64.Checksum([]byte("123456789"), t))
}
