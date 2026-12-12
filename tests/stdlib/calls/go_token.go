package main

import "go/token"

func main() {
	println(token.IsIdentifier("Hello"), token.IsIdentifier("func"), token.IsExported("Écho"), token.IsKeyword("go"))
}
