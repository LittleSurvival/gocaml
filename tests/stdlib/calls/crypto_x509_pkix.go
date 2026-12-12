package main

import "crypto/x509/pkix"

func main() {
	var name pkix.Name
	println(name.String() == "")
}
