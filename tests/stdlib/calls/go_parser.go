package main

import "go/parser"

func main() {
	expr, err := parser.ParseExpr("1+2")
	println(expr != nil, err == nil)
}
