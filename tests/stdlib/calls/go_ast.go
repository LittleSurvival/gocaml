package main

import "go/ast"

func main() {
	println(ast.IsExported("Count"), ast.IsExported("π"))
}
