package main

import "math"

func main() {
	const lo, hi = math.MinInt64, math.MaxInt64
	println(lo, hi, uint64(math.MaxUint64))
}
