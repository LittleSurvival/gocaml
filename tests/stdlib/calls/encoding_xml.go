package main

import "encoding/xml"

func main() {
	b, err := xml.Marshal("x<y")
	println(string(b), err == nil)
}
