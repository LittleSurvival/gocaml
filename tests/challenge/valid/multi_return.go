package main

func divmod(a, b int) (q, r int) {
	q = a / b
	r = a % b
	return
}

func split(a int) (int, int) {
	return divmod(a, 4)
}

func main() {
	q, r := split(19)
	println(q, r)
	q, _ = divmod(q, r)
	println(q)
}
