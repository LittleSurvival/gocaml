package main

func mark(n int) int {
	print(n)
	return n
}

func main() {
	for i := 0; i < 6; i++ {
		switch mark(i) {
		case mark(0):
			continue
		case mark(1):
			print("one")
			fallthrough
		default:
			print("default")
			fallthrough
		case mark(2), mark(3):
			switch {
			case i == 3:
				break
			default:
				print(i)
			}
			break
		case mark(4):
			for {
				print("four")
				break
			}
		}
		println("end")
	}
	switch {
	}
}
