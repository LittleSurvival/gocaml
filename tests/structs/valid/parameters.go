package main

import "fmt"

type Counter struct {
	amount  int
	enabled bool
}

func bump(c Counter) Counter {
	if c.enabled {
		c.amount++
	}
	return c
}

func main() {
	before := Counter{4, true}
	after := bump(before)
	fmt.Println(before, after, bump(after).amount)
}
