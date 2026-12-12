package main

import "go/build/constraint"

func main() {
	println(constraint.IsGoBuild("//go:build linux"), constraint.IsPlusBuild("// +build linux"))
}
