package main

func main() {
	s := make([]uint8, 1, 5)
	limit := uint64(18446744073709551615)
	_ = s[1:limit]
}
