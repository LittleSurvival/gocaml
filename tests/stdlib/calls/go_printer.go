package main

import "go/printer"
import "bytes"    // helper
import "go/token" // helper
import "go/ast"   // helper

func main() {
	buf := bytes.NewBuffer(nil)
	err := printer.Fprint(buf, token.NewFileSet(), ast.NewIdent("hello"))
	println(buf.String(), err == nil)
}
