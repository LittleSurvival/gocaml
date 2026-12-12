package main

import "net/rpc/jsonrpc"

func main() {
	println(jsonrpc.NewClientCodec(nil) != nil)
}
