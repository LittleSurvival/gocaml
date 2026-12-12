package main

import (
	"fmt"
	"runtime/cgo"
)

func main() {
	h := cgo.NewHandle("跨語言")
	fmt.Printf("%T %s\n", h.Value(), h.Value())
	h.Delete()
}
