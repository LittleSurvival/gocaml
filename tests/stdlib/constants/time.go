package main

import "time"

func main() {
	const span = 2*time.Hour + 15*time.Minute
	println(span, time.RFC3339)
}
