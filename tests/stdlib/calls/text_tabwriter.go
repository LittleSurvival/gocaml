package main

import "text/tabwriter"

func main() {
	w := tabwriter.NewWriter(nil, 0, 0, 1, ' ', 0)
	println(w != nil)
}
