package main

import "fmt"

func main() {
	a := struct {
		id int
		ok bool
	}{id: 12}
	var b struct {
		id int
		ok bool
	}
	b = a
	b.id += 3
	b.ok = !b.ok
	fmt.Println(a, b, a == b, b.id)
}
