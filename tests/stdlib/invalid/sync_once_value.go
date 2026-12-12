package main

import "sync"

func wrong(n int) int { return n }

func main() {
	closure := sync.OnceValue(wrong) // ERROR
	println(closure())
}
