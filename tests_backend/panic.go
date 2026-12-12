package main

func reason(s string) string {
	println("evaluating")
	return s + "!\x00\nend"
}

func main() {
	panic(reason("stop"))
}
