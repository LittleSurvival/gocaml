package main

import "plugin"

func main() {
	var p plugin.Plugin
	_, err := p.Lookup("missing")
	println(err != nil)
}
