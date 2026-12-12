package main

func index(s string) byte { return s['a' + (1<<33)] }
func main() { println("x"[0]) }
