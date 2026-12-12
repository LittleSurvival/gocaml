package main

import "math/big"

func main() {
	n := big.NewInt(42)
	println(n.Int64(), n.Text(16), n.BitLen())
}
