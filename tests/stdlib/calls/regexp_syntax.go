package main

import "regexp/syntax"

func main() {
	println(syntax.IsWordChar('_'), syntax.IsWordChar('漢'))
}
