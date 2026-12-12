package main

import "text/template"

func main() {
	println(template.HTMLEscapeString("<a>"), template.JSEscapeString("a=b"))
}
