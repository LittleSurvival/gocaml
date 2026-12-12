package main

type Number int

func (n Number) Twice() Number { return 2 * n }

const value = Number(2).Twice()

func main() {}
