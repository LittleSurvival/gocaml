package main

import "container/list"

func main() {
	lst := list.New()
	println(lst.Len(), lst.Front() == nil)
	lst.Init()
	println(lst.Len())
}
