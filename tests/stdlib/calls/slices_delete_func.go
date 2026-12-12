package main

import "slices"

func odd(x int) bool { return x%2 != 0 }

func main() {
	original := []int{1, 2, 3, 4, 5, 6}
	kept := slices.DeleteFunc(original, odd)
	println(len(kept), kept[0], kept[1], kept[2])
	kept[1] = 99
	// Go 1.22 also clears the discarded tail in the original backing array.
	println(original[1], original[3], original[4], original[5])
}
