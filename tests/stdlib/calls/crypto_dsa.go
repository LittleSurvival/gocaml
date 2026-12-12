package main

import "crypto/dsa"
import "strings" // helper

func main() {
	err := dsa.GenerateParameters(new(dsa.Parameters), strings.NewReader(""), dsa.L1024N160)
	println(err != nil)
}
