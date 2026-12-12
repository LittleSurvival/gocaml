package main

import "expvar"

func main() {
	println(expvar.Get("gocaml-missing-variable") == nil)
}
