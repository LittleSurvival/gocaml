package main

func mark(x int) int {
	print(x)
	return x
}

func main() {
	a := int64(-9223372036854775808)
	b := uint64(18446744073709551615)
	println(min(a, 0), max(a, 0), min(b, 0), max(b, 0))
	println(min(mark(3), mark(4), mark(1)), max(mark(0), mark(6), mark(2)))
	s := "a"
	t, u := s+"z", s+"x"
	v := min(t, u, t)
	w := max(t, t, u)
	t, u = "", ""
	println(v, w, min(v), max(w))
}
