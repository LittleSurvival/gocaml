package main

import conv "strconv"

func main() {
	println(conv.Itoa(7))
	println(strconv.Itoa(8)) // ERROR
}
