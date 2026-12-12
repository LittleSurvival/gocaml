package main

import "net/smtp"

func main() {
	println(smtp.PlainAuth("", "", "", "example.invalid") != nil)
}
