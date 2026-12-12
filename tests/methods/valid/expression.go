package main

type Dividend int

func parts() (Dividend, int) {
	print("parts")
	return 17, 5
}

func (n Dividend) Divide(d int) (q, r int) {
	q, r = int(n)/d, int(n)%d
	return
}

func join(q, r int) int { return q*100 + r }

func main() {
	q, r := Dividend.Divide(parts())
	println(q, r, join(Dividend(31).Divide(6)))
	println(Dividend.Divide(23, 4))
}
