package main

import "text/template/parse"

func main() {
	t := parse.New("example")
	println(t != nil)
}
