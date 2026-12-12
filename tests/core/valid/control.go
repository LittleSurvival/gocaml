package main

func gcd(a, b int) int {
	for b != 0 {
		a, b = b, a%b
	}
	return a
}

func main() {
	sum := 0
	for i := 1; i <= 32; i++ {
		if i%3 == 0 {
			continue
		}
		if i == 30-1 {
			break
		}
		sum += gcd(i, 144)
	}
	println(sum)
}
