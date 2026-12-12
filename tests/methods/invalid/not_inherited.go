package main

type Base int
type Other Base

func (Base) Get() int { return 1 }

func main() { println(Other(3).Get()) }
