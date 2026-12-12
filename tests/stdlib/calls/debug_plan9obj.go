package main

import "debug/plan9obj"
import "strings" // helper

func main() {
	f, err := plan9obj.NewFile(strings.NewReader("invalid"))
	println(f == nil, err != nil)
}
