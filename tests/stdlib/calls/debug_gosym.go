package main

import "debug/gosym"

func main() {
	println(gosym.NewLineTable(nil, 0) != nil)
}
