package main

import "fmt"

const limit = 100

func main() {
	var composite [limit + 1]bool
	for p := 2; p*p <= limit; p++ {
		if !composite[p] {
			for i := p * p; i <= limit; i += p {
				composite[i] = true
			}
		}
	}
	count := 0
	for i, marked := range composite {
		if i >= 2 && !marked {
			count++
			fmt.Print(i, " ")
		}
	}
	fmt.Println()
	fmt.Println("primes:", count)
}
