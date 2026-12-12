package main

func f() int {
L:
	for {
		for {
			break L
		}
	}
}
func main() {}
