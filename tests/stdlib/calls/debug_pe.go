package main

import "debug/pe"
import "strings" // helper

func main() {
	f, err := pe.NewFile(strings.NewReader("invalid"))
	println(f == nil, err != nil)
}
