package main

type Node struct{ N int }
type Ptr *Node

func (p Ptr) Get() int { return p.N }

func main() {}
