package main

import "strings"

func main() {
	line := "a\x00B漢"
	println(strings.Count(line, ""), strings.EqualFold("Straße", "STRAßE"), strings.IndexByte(line, 0))
	println(strings.Cut(line, "\x00"))
	println(strings.Repeat(strings.TrimSpace("  xy  "), 3))
}
