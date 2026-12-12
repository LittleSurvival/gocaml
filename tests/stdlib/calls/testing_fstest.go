package main

import "testing/fstest"

func main() {
	var fs fstest.MapFS
	data, err := fs.ReadFile("absent")
	println(data == nil, err != nil)
}
