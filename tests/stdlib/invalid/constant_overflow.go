package main

import "net/http"

func main() {
	var code uint8 = http.StatusNotFound // ERROR
	println(code)
}
