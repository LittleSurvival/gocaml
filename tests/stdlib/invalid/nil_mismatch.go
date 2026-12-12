package main

import "strconv"

func main() {
	_, err := strconv.Atoi("12")
	println(err == 0) // ERROR
}
