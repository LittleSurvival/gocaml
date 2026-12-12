package main

func main() {
	type Flag bool
	panic(Flag(true))
}
