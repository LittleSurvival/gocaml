package main

import "slices"
import "math" // helper

func main() {
	x := []float64{3.5, 0.25, math.NaN(), -2.75, 0.0}
	slices.Sort(x)
	println(math.IsNaN(x[0]), x[1] == -2.75, x[2] == 0.0, x[3] == 0.25, x[4] == 3.5)
}
