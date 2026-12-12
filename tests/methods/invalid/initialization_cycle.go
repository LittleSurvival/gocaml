package main

type Index int

var current = Index(0).Read()

func (Index) Read() int { return current }

func main() {}
