package main

type Cause string

func main() {
	msg := "line\n"
	panic(Cause(msg + "\x00\""))
}
