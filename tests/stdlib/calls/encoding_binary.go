package main

import "encoding/binary"

func main() {
	v := binary.AppendUvarint([]byte{}, 300)
	println(len(v), v[0], v[1])
	println(binary.Uvarint(v))
	println(binary.Varint([]byte{1}))
}
