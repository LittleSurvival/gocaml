package main

import "go/doc"

func main() {
	println(doc.IsPredeclared("append"), doc.IsPredeclared("doit"))
}
