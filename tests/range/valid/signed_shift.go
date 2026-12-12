package main

func main() {
	n := 7
	var i int8
	count := 0
	for i = range 1 << n {
		count++
		if count >= 5 {
			break
		}
	}
	println(i, count)
}
