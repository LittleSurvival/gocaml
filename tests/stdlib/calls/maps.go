package main

import "maps"
import "net/url" // helper

func main() {
	source, err := url.ParseQuery("k=one&v=two")
	cloned := maps.Clone(source)
	cloned.Set("k", "changed")
	println(err == nil, source.Get("k"), cloned.Get("k"), cloned.Get("v"))
}
