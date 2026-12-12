package main

import "fmt"

func main() {
	s := "A台灣\x00z"
	a, b := []byte(s), []byte(s)
	view := a[1:7]
	before := string(view)
	copy(view, "ABC")
	fmt.Println(s, before, string(a), string(b), b[1] == a[1])
	x, y := []rune(s), []rune(s)
	word := string(x[1:3])
	x[1] = '風'
	fmt.Println(s, word, string(x), string(y), x[1] == y[1])
}
