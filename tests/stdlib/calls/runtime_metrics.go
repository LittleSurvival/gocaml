package main

import "runtime/metrics"

func main() {
	var v metrics.Value
	println(v.Kind() == metrics.KindBad)
}
