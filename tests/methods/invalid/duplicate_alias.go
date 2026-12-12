package main

type Distance int
type Length = Distance

func (Distance) Unit() int    { return 1 }
func (Length) Unit(n int) int { return n }

func main() {}
