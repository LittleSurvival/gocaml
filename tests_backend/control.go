package main

func test(x int) bool {
	print(x)
	return x%2 == 0
}

func many(a, b, c, d, e, f, g, h, i int) (int, string, int, bool) {
	return a + b + c + d, "ok", e + f + g + h + i, i%2 == 1
}

func main() {
	println(many(1, 2, 3, 4, 5, 6, 7, 8, 9))
	for i := 0; i < 4; i++ {
		if test(i) && (test(i+1) || test(i+2)) {
			continue
		}
		for j := 0; j < 5; j++ {
			if j == 1 {
				break
			}
			println(i, j)
		}
	}
}
