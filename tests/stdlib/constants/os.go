package main

import "os"

func main() {
	println(os.PathSeparator, os.PathListSeparator, os.O_RDONLY)
}
