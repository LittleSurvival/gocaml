package main

import "fmt"

func main() {
	type Count int
	type Sample struct {
		value Count
		ok    bool
	}
	x := Sample{value: 11}
	{
		type Sample struct{ value bool }
		y := Sample{value: true}
		x.ok = y.value
	}
	fmt.Println(x)
}
