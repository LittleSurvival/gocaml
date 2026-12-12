package main

import "slices"

func main() {
	slices.Sort([]float64{1.5, true}) // ERROR
}
