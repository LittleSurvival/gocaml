package main

import "slices"

func main() {
	slices.Sort([]bool{true, false}) // ERROR
}
