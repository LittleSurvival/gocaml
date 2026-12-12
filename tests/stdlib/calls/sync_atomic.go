package main

import "sync/atomic"

func main() {
	var n atomic.Int64
	println(n.Add(5), n.Load(), n.Swap(3), n.Load())
}
