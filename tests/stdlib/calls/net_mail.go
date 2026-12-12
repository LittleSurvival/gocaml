package main

import "net/mail"

func main() {
	addr, err := mail.ParseAddress("Name <a@example.com>")
	println(err == nil, addr.String())
}
