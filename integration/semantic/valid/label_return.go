package main

func pick(n int) int {
Next:
	for {
		if n == 0 {
			return n
		}
		for {
			n--
			if n > 1 {
				continue Next
			}
			break
		}
	}
}
func main() { println(pick(4)) }
