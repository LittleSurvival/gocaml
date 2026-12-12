package main

import "mime"

func main() {
	println(mime.BEncoding.Encode("UTF-8", "plain text"))
}
