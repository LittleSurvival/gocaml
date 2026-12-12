package main

import "encoding/json"

func main() {
	println(json.Valid([]byte("{\"n\":42}")), json.Valid([]byte("[1,]")))
}
