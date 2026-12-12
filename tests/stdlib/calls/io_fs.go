package main

import "io/fs"

func main() {
	println(fs.ValidPath("a/b"), fs.ValidPath("../a"), fs.ValidPath("."))
}
