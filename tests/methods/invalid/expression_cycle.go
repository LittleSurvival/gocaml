package main

type Index int

var current = Index.Read(0)

func (Index) Read() int { return current }

func main() {}
