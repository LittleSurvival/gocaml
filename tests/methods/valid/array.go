package main

import "fmt"

type Vector [3]int

func (v Vector) Shift(delta int) Vector {
	for i := range v {
		v[i] += delta
	}
	return v
}

func (v Vector) Window() []int { return v[1:] }

func main() {
	v := Vector{1, 2, 3}
	w := v.Shift(2)
	view := Vector.Window(w)
	view[0] = 99
	fmt.Println(v, w, view, v.Shift(-1)[2])
}
