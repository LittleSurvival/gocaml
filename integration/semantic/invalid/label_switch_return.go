package main

func f() int {
L:
	switch {
	default:
		for {
			break L
		}
	}
}
func main() {}
