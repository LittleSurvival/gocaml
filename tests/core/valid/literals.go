package main

func main() {
	const 千 = 1_000
	const result = (1 << 100) >> 99
	值 := 0xff + 0o10 + 0b101 + 010 + 千
	println(值, result, "中\u6587", "\xE4\xB8\xAD")
}
