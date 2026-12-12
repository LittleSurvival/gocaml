package main

import "net/rpc"

func main() {
	println(rpc.NewServer() != nil)
}
