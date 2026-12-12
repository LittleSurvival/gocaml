package main

import "bytes"

func main() {
	println(bytes.Compare([]int{1}, []byte{1})) // ERROR
}
