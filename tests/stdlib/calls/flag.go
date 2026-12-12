package main

import "flag"

func main() {
	set := flag.NewFlagSet("example", flag.ContinueOnError)
	println(set.Name(), set.Parsed(), set.NFlag())
}
