package main

func primeCount(limit int) int {
	composite := make([]bool, limit+1)
	count := 0
	for candidate := 2; candidate <= limit; candidate++ {
		if composite[candidate] {
			continue
		}
		count++
		for i := candidate * candidate; i <= limit; i += candidate {
			composite[i] = true
		}
	}
	return count
}

func main() {
	n := 1000002
	println(primeCount(n))
}
