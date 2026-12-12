package main

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"strings"
)

func main() {
	n := 1000
	data := []byte(strings.Repeat("Go + OCaml\n", 64))
	for i := 0; i < n; i++ {
		sum := sha256.Sum256(data)
		data = sum[:]
	}
	fmt.Println(hex.EncodeToString(data))
}
