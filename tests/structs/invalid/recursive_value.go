package main

type A struct{ B B }
type B struct{ A A }

func main() {}
