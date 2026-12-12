package main

import "mime/multipart"

func main() {
	println(multipart.NewReader(nil, "delimiter") != nil)
}
