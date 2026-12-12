package main

import "net/http/httputil"

func main() {
	println(httputil.NewChunkedReader(nil) != nil)
}
