package main

func main() {
	n := 8
	s := 0
	for i := range n {
		n = 0
		if i%2 == 1 {
			continue
		}
		s += i
	}
	for range -3 {
		s++
	}
	println(s)
}
