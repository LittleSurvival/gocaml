package main

import (
	"bytes"
	"time"
)

func mutate(b bytes.Buffer) {
	b.WriteString("x")
	println(b.Len())
}

func pair() (bytes.Buffer, bytes.Buffer) {
	var b bytes.Buffer
	return b, b
}

func main() {
	var original bytes.Buffer
	second := original
	second.WriteString("abc")
	mutate(original)
	println(original.Len(), second.Len())

	a, b := pair()
	b.WriteString("x")
	println(a.Len(), b.Len())

	m := make(map[int]bytes.Buffer)
	local := m[7]
	local.WriteString("y")
	println(local.Len(), len(m))

	t := time.Unix(0, 0)
	err := t.UnmarshalText([]byte("2024-01-01T00:00:00Z"))
	println(err == nil, t.Year())
}
