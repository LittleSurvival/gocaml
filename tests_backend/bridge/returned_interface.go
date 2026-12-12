package main

func noError() error { return nil }

func main() {
	_ = noError()
	println(noError() == nil)
}
