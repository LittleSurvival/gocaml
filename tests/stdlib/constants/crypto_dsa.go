package main

import "crypto/dsa"

func main() {
	println(dsa.L1024N160, dsa.L2048N224)
}
