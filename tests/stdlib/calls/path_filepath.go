package main

import fp "path/filepath"

func main() {
	println(fp.Clean("x/./y/../z"), fp.Base("/a/b/"), fp.IsAbs("/tmp"))
	rel, err := fp.Rel("/a/b", "/a/d")
	println(rel, err == nil)
}
