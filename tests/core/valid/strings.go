package main

import "fmt"

func greet(name string) string {
	return "你好，" + name
}

func main() {
	s := greet("Go")
	print(s, "\n")
	fmt.Print(1, true, s, 4, 5)
	fmt.Println()
	fmt.Println(s, len(s), "a\x00b", s == "你好，Go", s > "a")
}
