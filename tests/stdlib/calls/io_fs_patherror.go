package main

import "io/fs"

func main() {
	println(fs.ErrNotExist.Error(), fs.ValidPath("a/./b"))
}
