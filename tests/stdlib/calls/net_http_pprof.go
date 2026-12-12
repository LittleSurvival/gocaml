package main

import "net/http/pprof"

func main() {
	println(pprof.Handler("goroutine") != nil)
}
