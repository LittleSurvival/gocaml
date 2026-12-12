package main

import "net/http/cookiejar"

func main() {
	jar, err := cookiejar.New(nil)
	println(jar != nil, err == nil)
}
