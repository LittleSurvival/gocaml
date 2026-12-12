package main

func fail() int {
	panic(int8(-128))
}

func main() {
	println(fail())
}
