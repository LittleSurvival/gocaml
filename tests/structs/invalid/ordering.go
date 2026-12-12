package main

type Item struct{ n int }

func main() {
	a, b := Item{1}, Item{2}
	println(a < b)
}
