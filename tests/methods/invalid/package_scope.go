package main

type T int

func (T) Local() int { return 1 }

func main() { println(Local()) }
