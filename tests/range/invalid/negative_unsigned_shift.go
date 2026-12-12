package main

func main() {
	n := 1
	var i uint8
	for i = range -1 << n {
		println(i)
		break
	}
}
