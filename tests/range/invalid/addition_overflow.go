package main

func main() {
	n := 3
	var i int8
	for i = range 1<<n + 128 {
		println(i)
		break
	}
}
