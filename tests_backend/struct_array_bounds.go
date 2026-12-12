package main

type pair struct {
	lo, hi uint8
}

func rhs() pair {
	println("rhs")
	return pair{1, 2}
}

func main() {
	var a [2]pair
	i := len(a)
	a[i] = rhs()
	println(a[0].hi)
}
