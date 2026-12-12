package main

func main() {
	var a [2]byte
	n := uint64(3)
	_ = a[0:1:n]
}
