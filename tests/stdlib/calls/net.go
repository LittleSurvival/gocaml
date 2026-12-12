package main

import "net"

func main() {
	hp := net.JoinHostPort("2001:db8::1", "8080")
	host, port, err := net.SplitHostPort(hp)
	println(hp, host, port, err == nil)
}
