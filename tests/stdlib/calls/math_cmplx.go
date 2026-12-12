package main

import "math/cmplx"

func main() {
	println(cmplx.IsNaN(cmplx.NaN()), cmplx.IsInf(cmplx.Inf()))
}
