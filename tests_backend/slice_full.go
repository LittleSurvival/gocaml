package main

func main() {
	s := make([]uint32, 1, 5)
	lo, hi, limit := 1, 4, 3
	_ = s[lo:hi:limit]
}
