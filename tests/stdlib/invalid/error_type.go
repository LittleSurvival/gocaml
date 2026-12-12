package main

import "strconv"

func main() {
	var s string
	_, s = strconv.Atoi("1") // ERROR
	println(s)
}
