package main

import "time"

func main() {
	var d int64 = time.Second // ERROR
	println(d)
}
