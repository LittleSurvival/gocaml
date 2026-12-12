package main

import (
	"errors"
	"fmt"
	"runtime"
)

func main() {
	maps := make([]map[string]int, 1)
	maps[0] = map[string]int{"k": 1}
	m := maps[0]
	m["k"] = 2
	println(maps[0]["k"])
	maps[0] = map[string]int{"k": 3}
	println(m["k"], maps[0]["k"])

	views := make([][]string, 1)
	views[0] = []string{"a"}
	v := views[0]
	v[0] = "b"
	println(views[0][0])
	views[0] = []string{"c"}
	println(v[0], views[0][0])

	values := make([]any, 1)
	values[0] = 12
	first := values[0]
	values[0] = nil
	fmt.Printf("%T %v %t\n", first, first, first == nil)

	errs := make([]error, 1)
	errs[0] = errors.New("before")
	old := errs[0]
	errs[0] = nil
	runtime.GC()
	println(old == nil, old.Error())
}
