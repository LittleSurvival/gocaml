package main

import "go/build"

func main() {
	println(build.IsLocalImport("./x"), build.IsLocalImport("example.org/x"))
}
