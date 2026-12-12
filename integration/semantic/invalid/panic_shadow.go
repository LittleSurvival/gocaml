package main
func panic(s string) { println(s) }
func f() int { panic("not the builtin") }
func main() { println(f()) }
