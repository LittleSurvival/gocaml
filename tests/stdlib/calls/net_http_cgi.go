package main

import "net/http/cgi"

func main() {
	req, err := cgi.RequestFromMap(nil)
	println(req == nil, err != nil)
}
