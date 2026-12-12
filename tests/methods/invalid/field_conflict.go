package main

type Item struct{ ID int }

func (Item) ID() int { return 1 }

func main() {}
