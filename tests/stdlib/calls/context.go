package main

import "context"

func main() {
	ctx := context.Background()
	println(ctx.Err() == nil, context.Cause(ctx) == nil)
}
