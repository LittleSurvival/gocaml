package main

type Small uint8

func step(i Small) Small { return i + 1 }

func main() {
	n := Small(4)
	for i := range n {
		println(step(i))
	}
	var end Small
	for end = range 3 {
	}
	println(end)
}
