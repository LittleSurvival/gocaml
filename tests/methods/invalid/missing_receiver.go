package main

type Key int

func (k Key) Get() int { return int(k) }

func main() { println(Key.Get()) }
