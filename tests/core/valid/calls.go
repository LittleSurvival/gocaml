package main

func odd(n int) bool {
	if n == 0 {
		return false
	}
	return even(n - 1)
}

func even(n int) bool {
	if n == 0 {
		return true
	} else {
		return odd(n - 1)
	}
}

func fact(n int) int {
	if n <= 1 {
		return 1
	}
	return n * fact(n-1)
}

func main() {
	println(odd(13), even(8), fact(12))
}
