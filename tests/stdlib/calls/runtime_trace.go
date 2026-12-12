package main

import "runtime/trace"

func main() {
	println(trace.IsEnabled())
}
