package main

import "unicode/utf8"

func main() {
	const longest = utf8.UTFMax
	println(longest, utf8.RuneError, utf8.RuneSelf)
}
