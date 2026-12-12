package main

import "crypto/md5"

func main() {
	h := md5.New()
	println(h.Size(), h.BlockSize(), len(h.Sum(nil)))
}
