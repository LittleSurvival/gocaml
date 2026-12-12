package main

import (
	"bytes"
	"fmt"
)

func main() {
	var m map[string]int
	var list []string
	p := new(bytes.Buffer)
	p = nil
	var boxedMap any = m
	var boxedList any = list
	var boxedPointer any = p
	var empty error
	var boxedError any = empty
	println(boxedMap == nil, boxedList == nil, boxedPointer == nil, boxedError == nil)
	fmt.Printf("%T|%T|%T|%T\n", boxedMap, boxedList, boxedPointer, boxedError)
}
