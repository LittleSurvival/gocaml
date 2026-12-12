package main

var x = y
var y = f()

func f() int { return x }
func main() {}
