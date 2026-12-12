package main

func bound(x int) int {
	print(x)
	return x
}

func main() {
	s := "中文" + string(0)
	text := s + "😀abc"
	part := text[bound(1):bound(8)]
	text = ""
	println(part, len(part), part[:], part[2:5], part[len(part):])
	var empty string
	println(empty[:], part[:uint16(4)], part[int8(3):], s[:0])
}
