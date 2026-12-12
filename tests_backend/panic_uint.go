package main

type Code uint64

func main() {
	panic(Code(18446744073709551615))
}
