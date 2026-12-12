package main

type Offset int

var first = Offset(2).Apply()
var second = Offset.Add(3)
var delta = seed()

func seed() Offset {
	print("seed ")
	return 10
}

func (n Offset) Apply() Offset {
	print("apply ")
	return n.Add()
}

func (n Offset) Add() Offset {
	print("add ")
	return n + delta
}

func main() { println(first, second, delta) }
