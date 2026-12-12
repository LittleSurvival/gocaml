package main

import "fmt"

type Ignored struct {
	_ string
	n int
	_ bool
}

func trace(x string) string {
	println(x)
	return x + x
}

func main() {
	a := Ignored{trace("call"), 1, true}
	b := Ignored{"different", 1, false}
	fmt.Println(a, b, a == b)
	var empty struct{}
	fmt.Println(empty == struct{}{}, empty)
	x := struct {
		a int
		b string
	}{b: trace("anonymous"), a: 3}
	fmt.Println(x, x.a, x.b)
}
