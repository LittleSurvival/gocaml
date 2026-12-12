package main

import "net/http/httptrace"
import "context" // helper

func main() {
	println(httptrace.ContextClientTrace(context.Background()) == nil)
}
