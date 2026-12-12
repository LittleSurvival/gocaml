package main
type Raw uint8
func main() { x := make([]Raw, 3); copy(x, "hi") }
