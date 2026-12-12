package main

import "strconv"

func main() {
	println(strconv.Itoa(nil)) // ERROR
}
