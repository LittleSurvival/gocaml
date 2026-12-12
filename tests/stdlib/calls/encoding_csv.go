package main

import "encoding/csv"

func main() {
	r := csv.NewReader(nil)
	println(r.InputOffset())
}
