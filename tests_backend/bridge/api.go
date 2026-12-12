package main

import (
	"bytes"
	"crypto/sha256"
	"math"
	"runtime"
	"strconv"
	"strings"
)

func main() {
	x := strings.ToUpper("a\x00b")
	d := math.Sqrt(225)
	digest := sha256.Sum256([]byte("abc"))
	println(x, int(d), digest[0])
	n, err := strconv.Atoi("17")
	println(n, err == nil)
	n, err = strconv.Atoi("ab")
	println(n, err != nil, err.Error())

	source := make([]byte, 6, 16)
	copy(source, "abCDef")
	reader := bytes.NewReader(source)
	source[1] = 'X'
	source = nil
	runtime.GC()
	var target [6]byte
	n, err = reader.Read(target[:])
	println(n, err == nil, string(target[:]))

	b := bytes.NewBuffer(target[:])
	first := b.Bytes()
	second := b.Bytes()
	first[2] = 'Y'
	second[3] = 'Z'
	println(string(first), string(second), b.String())
	first, second = nil, nil
	runtime.GC()
	prefix := b.Next(2)
	alias := b.Bytes()
	alias[1] = 'Q'
	prefix[0] = 'A'
	println(string(prefix), b.String())
	prefix, alias = nil, nil
	b.Grow(4096)
	runtime.GC()
	view := b.Bytes()
	view[0] = 'W'
	println(string(view), b.String())
	b = nil
	runtime.GC()
	println(string(view))
}
