package main

import "os"

func main() {
	println(os.IsPathSeparator('/'), os.IsPathSeparator('a'))
}
