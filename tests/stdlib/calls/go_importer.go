package main

import "go/importer"

func main() {
	println(importer.Default() != nil)
}
