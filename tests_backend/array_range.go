package main

import "fmt"

func values() [4]int {
	println("make")
	return [4]int{5, 8, 13, 21}
}

func main() {
	arr := values()
	for i, x := range arr {
		arr[(i+1)%len(arr)]++
		println(i, x)
	}
	fmt.Println(arr, len(values()), cap(arr))
	for i := range values() {
		println(i)
	}
}
