package main

import "mime/quotedprintable"

func main() {
	println(quotedprintable.NewReader(nil) != nil)
}
