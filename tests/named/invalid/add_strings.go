package main

type Text string

func main() {
	s := "go"
	t := Text("!")
	println(s + t)
}
