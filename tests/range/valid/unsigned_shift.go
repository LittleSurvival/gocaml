package main

func main() {
	n := 8
	var i uint8
	for i = range 1 << n {
		if i == 2 {
			break
		}
	}
	println(i)

	count := 0
	for i = range 1<<n + 1 {
		count++
		if count >= 3 {
			break
		}
	}
	println(count)
}
