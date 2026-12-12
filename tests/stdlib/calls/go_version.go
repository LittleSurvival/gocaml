package main

import "go/version"

func main() {
	println(version.IsValid("go1.22.12"), version.Lang("go1.22.12"), version.Compare("go1.22.9", "go1.22.12"))
}
