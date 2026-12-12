package main

import "container/ring"

func main() {
	r := ring.New(4)
	println(r.Len(), r.Next().Len(), r.Move(-2).Len())
}
