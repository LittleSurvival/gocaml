package main

func f() {
L:
	for {
		break L
	}
}
func main() {
	for {
		continue L
	}
}
