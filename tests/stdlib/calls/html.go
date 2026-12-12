package main

import "html"

func main() {
	s := html.EscapeString("<em>&'漢</em>")
	println(s, html.UnescapeString(s))
}
