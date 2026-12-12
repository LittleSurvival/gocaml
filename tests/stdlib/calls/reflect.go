package main

import "reflect"

func main() {
	v := reflect.TypeOf("hello")
	println(v.Name(), v.Kind().String(), v.Size())
}
