package main

import "path"

func main() {
	println(path.Clean("/x//y/../z"), path.Base("/a/b/"), path.Ext("a.go"))
	println(path.Split("/x/a.go"))
	ok, err := path.Match("[ab]?*", "ax")
	println(ok, err == nil)
}
