package main

import (
	"bytes"
	"runtime"
)

func escape(i int) []byte {
	// The buffer is the only remaining Go owner between these calls.
	b := bytes.NewBuffer([]byte("  0123456789  "))
	if i%128 == 0 {
		runtime.GC()
	}
	u, v := b.Bytes(), b.Bytes()
	u[2] = byte(i)
	v[3] = byte(i >> 3)
	return v[2:12]
}

func main() {
	total := 0
	for i := range 4096 {
		s := escape(i)
		if i%128 == 0 {
			runtime.GC()
		}
		t := bytes.Clone(s)
		s[4]++
		total += int(t[0]) + int(t[1]) + int(t[4]) + int(s[4])
		// A new owner for the shifted slice overlaps the input's root.
		b := bytes.NewBuffer(s[2:])
		x, y := b.Bytes(), b.Bytes()
		x[0] = '!'
		total += int(y[0]) + b.Len()
	}
	runtime.GC()
	println(total)
}
