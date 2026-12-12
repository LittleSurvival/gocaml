package main

import "go/printer"

func main() {
	println(printer.RawFormat, printer.UseSpaces, printer.TabIndent)
}
