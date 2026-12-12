package main

import "embed"

func main() {
	var files embed.FS
	content, err := files.ReadFile("missing")
	println(content == nil, err != nil)
}
