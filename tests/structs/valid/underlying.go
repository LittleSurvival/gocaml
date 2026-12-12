package main

import "fmt"

type Record struct {
	n     int
	valid bool
}
type Alias = Record
type Other Record

func main() {
	a := Record{8, true}
	var b struct {
		n     int
		valid bool
	} = a
	var c Alias = b
	d := Other(c)
	fmt.Println(a == b, c == Record(d), d)
}
