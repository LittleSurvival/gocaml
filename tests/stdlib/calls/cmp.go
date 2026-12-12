package main

import "cmp"

func main() {
	println(cmp.Compare("a", "b"), cmp.Compare(5, 5), cmp.Less(3, 7))
}
