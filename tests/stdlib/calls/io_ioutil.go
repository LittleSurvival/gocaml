package main

import "io/ioutil"

func main() {
	n, err := ioutil.Discard.Write([]byte("abc"))
	println(n, err == nil)
}
