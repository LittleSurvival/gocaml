package main

import "go/doc/comment"

func main() {
	var parser comment.Parser
	d := parser.Parse("hello")
	println(d != nil)
}
