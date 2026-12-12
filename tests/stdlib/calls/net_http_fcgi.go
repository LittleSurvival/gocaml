package main

import "net/http/fcgi"
import "net/http" // helper

func main() {
	req, err := http.NewRequest("GET", "/test", nil)
	println(err == nil, fcgi.ProcessEnv(req) == nil)
}
