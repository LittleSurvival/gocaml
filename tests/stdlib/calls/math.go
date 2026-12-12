package main

import "math"

func main() {
	println(math.Sqrt(81) == 9, math.IsNaN(math.NaN()), math.Float64bits(1))
}
