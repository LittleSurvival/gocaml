package main

func gcd(a, b int) int {
	for b != 0 {
		a, b = b, a%b
	}
	return a
}

func main() {
	n := 1000000
	sum := 0
	for j := 1; j <= n; j++ {
		sum += gcd(j, 314159)
	}
	println(sum)
}
