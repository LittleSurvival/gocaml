package main

type Toggle = Flag

func main() {
	var f Toggle
	println(f.Pick(1, 2), f.Flip().Pick(3, 4), Toggle.Pick(true, 5, 6))
}
