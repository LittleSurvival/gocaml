package main

import "testing/iotest"

func main() {
	println(iotest.ErrReader(nil) != nil)
}
