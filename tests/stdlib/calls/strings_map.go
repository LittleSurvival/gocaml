package main

import "strings"

var visits int

func translate(r rune) rune {
	visits++
	if r == '!' {
		return -1
	}
	if r == 'a' {
		return 'A'
	}
	return r
}

func main() {
	text := strings.Map(translate, "a!雪🦊a")
	println(text, visits)
	empty := strings.Map(translate, "")
	println(len(empty), visits)
}
