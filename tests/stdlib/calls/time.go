package main

import "time"

func main() {
	d, err := time.ParseDuration("1h2m3.04s")
	println(d.String(), d.Milliseconds(), err == nil)
}
