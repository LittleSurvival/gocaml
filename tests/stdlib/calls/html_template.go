package main

import "html/template"

func main() {
	println(template.HTMLEscapeString("<a>"), template.JSEscapeString("a=b"))
}
