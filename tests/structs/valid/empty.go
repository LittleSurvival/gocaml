package main

import "fmt"

type Empty struct{}

func main() {
	a := Empty{}
	b := struct{}{}
	fmt.Println(a, b, a == b, Empty{} == a)
}
