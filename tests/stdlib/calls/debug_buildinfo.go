package main

import "debug/buildinfo"
import "strings" // helper

func main() {
	v, err := buildinfo.Read(strings.NewReader("not an executable"))
	println(v == nil, err != nil)
}
