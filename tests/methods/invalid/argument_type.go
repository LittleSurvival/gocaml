package main

type Price int

func (p Price) Add(other Price) Price { return p + other }

func main() {
	x := 4
	println(Price(2).Add(x))
}
