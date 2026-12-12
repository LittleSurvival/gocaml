package main

import "text/scanner"

func main() {
	println(scanner.TokenString(scanner.Int), scanner.TokenString(scanner.String))
}
