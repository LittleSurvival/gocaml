package main

import (
	"fmt"
	"runtime"
	"strings"
	"unicode/utf8"
)

func main() {
	文字 := strings.ToUpper(strings.TrimSpace("  go 語言🦊  "))
	fmt.Println(runtime.GOOS, runtime.GOARCH, utf8.RuneCountInString(文字), 文字)
	print("a\x00é\r\n")
	println("尾")
}
