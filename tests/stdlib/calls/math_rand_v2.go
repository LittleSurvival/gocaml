package main

import r "math/rand/v2"

func main() {
	g := r.NewPCG(12, 34)
	println(g.Uint64(), g.Uint64())
}
