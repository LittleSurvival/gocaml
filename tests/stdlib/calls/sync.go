package main

import "sync"

func main() {
	println(sync.NewCond(nil) != nil)
}
