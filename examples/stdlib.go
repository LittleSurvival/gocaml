// Count words, encode a JSON object and fingerprint its exact UTF-8 bytes.
package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"slices"
	"strings"
)

func main() {
	counts := make(map[string]int)
	keys := []string{}
	for _, word := range strings.Fields("Go OCaml 台灣 Go 台灣 Go") {
		n, found := counts[word]
		if !found {
			keys = append(keys, word)
		}
		counts[word] = n + 1
	}
	slices.Sort(keys)
	data, err := json.Marshal(counts)
	if err != nil {
		panic(err.Error())
	}
	digest := sha256.Sum256(data)
	fmt.Printf("%s\n%s\nsha256=%s\n", strings.Join(keys, ", "), string(data), hex.EncodeToString(digest[:]))
}
