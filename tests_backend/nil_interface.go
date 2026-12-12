package main

func main() {
	_ = any(nil)
	println(error(nil) == nil, any(nil) != nil)
}
