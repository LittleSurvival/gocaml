package main

import "reflect"

func main() {
	println(reflect.TypeFor[int]().String(), reflect.TypeFor[int]().Bits())
	println(reflect.TypeFor[string]().String(), reflect.TypeFor[bool]().Kind().String())
}
