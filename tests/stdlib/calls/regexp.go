package main

import "regexp"

func main() {
	println(regexp.QuoteMeta("[a+b]*"))
	ok, err := regexp.MatchString("^α[0-9]+$", "α07")
	println(ok, err == nil)
	ok, err = regexp.MatchString("[", "x")
	println(ok, err != nil)
}
