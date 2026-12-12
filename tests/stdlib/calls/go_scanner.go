package main

import "go/scanner"
import "bytes"  // helper
import "errors" // helper

func main() {
	buf := bytes.NewBuffer(nil)
	scanner.PrintError(buf, errors.New("bad token"))
	print(buf.String())
}
