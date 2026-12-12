package main

type Item struct {
	_ int
	n int
}

func main() { _ = Item{_: 1, n: 2} }
