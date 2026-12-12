package main

import "reflect"

func main() {
	println(reflect.TypeFor[int, string]().String()) // ERROR
}
