package main

import "sync"

func wrong() int { return 1 }

func main() {
	closure := sync.OnceValues(wrong) // ERROR
	println(closure())
}
