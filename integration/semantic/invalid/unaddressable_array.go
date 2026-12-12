package main
func array() [2]int { return [2]int{} }
func main() { s := array()[:]; println(len(s)) }
