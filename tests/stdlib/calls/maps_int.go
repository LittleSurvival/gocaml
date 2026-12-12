package main

import "maps"

func main() {
	m := map[string]int{"zero": 0, "answer": 42}
	n, ok := m["zero"]
	println(n, ok, len(m))
	n, ok = m["missing"]
	println(n, ok, len(m))

	c := maps.Clone(m)
	println(maps.Equal(m, c))
	c["answer"] = 3
	println(m["answer"], c["answer"], maps.Equal(m, c))
	delete(c, "missing")
	delete(c, "zero")
	println(len(c), len(m))
	clear(c)
	println(len(c), len(m), m["answer"])
}
