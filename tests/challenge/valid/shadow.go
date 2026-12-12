package main

func main() {
	len := 8
	true := false
	int := "not a type"
	println(len, true, int)
	if len := len * 2; len > 10 {
		println(len, !true)
	}
	println(len)
}
