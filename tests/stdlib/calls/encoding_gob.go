package main

import "encoding/gob"

func main() {
	enc := gob.NewEncoder(nil)
	println(enc != nil)
}
