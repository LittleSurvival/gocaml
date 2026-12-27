package main

type T struct{}

func main() {
	p := new(T)
	{
		type T struct{}
		var q *T = p
		_ = q
	}
}
