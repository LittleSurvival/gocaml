package main

type A struct{ X int }
type B struct{ X int }

func main() { var a *A = new(B); _ = a }
