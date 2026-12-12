package main

import "net/netip"

func main() {
	addr, err := netip.ParseAddr("2001:0db8::1")
	println(err == nil, addr.Is6(), addr.IsLoopback(), addr.String())
}
