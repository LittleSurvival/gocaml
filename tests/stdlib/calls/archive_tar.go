package main

import "archive/tar"

func main() {
	h, err := tar.FileInfoHeader(nil, "")
	println(h == nil, err != nil)
}
