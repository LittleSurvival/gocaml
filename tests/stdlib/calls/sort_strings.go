package main

import "sort"
import "strings" // helper

func main() {
	items := []string{"梨", "pear", "apple", "", "pear"}
	alias := items
	println(sort.StringsAreSorted(items))
	sort.Strings(items)
	println(strings.Join(alias, "/"), items[0], items[4], sort.StringsAreSorted(items))
}
