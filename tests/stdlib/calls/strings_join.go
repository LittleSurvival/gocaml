package main

import "strings"

func main() {
	parts := []string{"林", "", "a\x00b"}
	parts = append(parts, "end", "!")
	for i, part := range parts {
		println(i, len(part), part)
	}
	println(parts[0], parts[len(parts)-1], strings.Join(parts, "|"))
}
