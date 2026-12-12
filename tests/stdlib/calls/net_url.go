package main

import "net/url"

func main() {
	x := url.QueryEscape("a + b/漢")
	s, err := url.QueryUnescape(x)
	println(x, s, err == nil)
	println(url.PathEscape("a/b?c"))
}
