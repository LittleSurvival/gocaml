package main

import "fmt"

type Config struct {
	width uint8
	ok    bool
}

var first = Config{ok: true, width: 255}
var snapshot = first

func main() {
	first.width++
	first.ok = false
	fmt.Println(first, snapshot, first != snapshot)
}
