package main

import "bufio"

func main() {
	b := []byte("hello world")
	n, w, err := bufio.ScanWords(b, true)
	println(n, string(w), err == nil)
	println(bufio.ErrFinalToken.Error())
}
