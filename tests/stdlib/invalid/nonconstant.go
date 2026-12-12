package main

import "time"

func main() {
	const d = time.Unix(0, 0) // ERROR
	println(d.Unix())
}
