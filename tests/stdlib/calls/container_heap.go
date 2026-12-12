package main

import "container/heap"
import "fmt" // helper

type H []int

func (h H) Len() int           { return len(h) }
func (h H) Less(i, j int) bool { return h[i] < h[j] }
func (h H) Swap(i, j int)      { h[i], h[j] = h[j], h[i] }

// Init and Fix work at a fixed length. Any resizing attempt must fail.
func (h H) Push(x any) { panic("unexpected Push") }
func (h H) Pop() any   { panic("unexpected Pop") }

func main() {
	h := H{7, 2, 8, 1, 4, 5}
	heap.Init(h)
	fmt.Println(h)
	h[5] = -3
	heap.Fix(h, 5)
	fmt.Println(h)
	h[0] = 12
	heap.Fix(h, 0)
	fmt.Println(h)
}
