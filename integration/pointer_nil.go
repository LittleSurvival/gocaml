package main

import "fmt"

type Row struct{ X int }

func value() int {
	fmt.Print("before store")
	return 1
}

func main() {
	var p *Row
	p.X = value()
}
