package main

import "runtime/coverage"
import "io" // helper

func main() {
	println(coverage.WriteMeta(io.Discard) != nil)
}
