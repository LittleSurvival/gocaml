package main

import "archive/zip"

func main() {
	d, err := zip.NewReader(nil, -1)
	println(d == nil, err != nil)
}
