package main

func value(n int) int {
Outer:
	for i := range n {
		for j := 0; j < n; j++ {
		Choice:
			switch {
			case i == j:
				continue Outer
			case i+j == 5:
				break Outer
			default:
				if j == 1 {
					break Choice
				}
				println(i, j)
			}
			print("x")
		}
	}
	return 7
}
func main() {
	Outer := 4
Outer:
	for i := 0; i < Outer; i++ {
		switch i {
		case 0:
			continue
		case 1:
			for {
				break
			}
		case 2:
			break Outer
		}
		println(i)
	}
_:
	println(value(8))
_:
}
