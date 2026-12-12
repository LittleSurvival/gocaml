package main

import "math/rand"

func main() {
	g := rand.New(rand.NewSource(17))
	println(g.Intn(1000), g.Intn(1000))
}
