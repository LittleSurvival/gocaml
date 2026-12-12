package main

import "slices"
import "strings" // helper

func main() {
	words := strings.Split("delta,beta,alpha,beta", ",")
	words = append(words, "gamma")
	slices.Sort(words)
	println(strings.Join(words, "."), words[2], len(words))
}
