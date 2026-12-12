package main

import "runtime/debug"

func main() {
	info, ok := debug.ReadBuildInfo()
	println(info != nil, ok)
}
