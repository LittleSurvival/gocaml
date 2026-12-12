package main

import "strconv"

func main() {
	_, err := strconv.Atoi("12z")
	println(err != nil, err.Error())
}
