package main

type T struct{ N int }

func f() T  { return T{} }
func main() { _ = &f().N }
