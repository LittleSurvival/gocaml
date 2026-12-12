package main

import "strings"
import "sort" // helper

func main() {
	frequency := make(map[string]int)
	keys := []string{}
	for _, word := range strings.Fields("pear 蘋果 apple pear 蘋果 pear") {
		count, seen := frequency[word]
		if !seen {
			keys = append(keys, word)
		}
		frequency[word] = count + 1
	}
	sort.Strings(keys)
	println(len(frequency), strings.Join(keys, ","))
	for _, key := range keys {
		println(key, frequency[key])
	}
}
