package main

import "log"

func main() {
	println(log.Default().Flags() == log.LstdFlags, log.Prefix() == "")
}
