package main

import "compress/bzip2"

func main() {
	reader := bzip2.NewReader(nil)
	println(reader != nil)
}
