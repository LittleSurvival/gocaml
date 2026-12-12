package main

type Width uint16
type Height uint16

func main() {
	w, h := Width(1), Height(1)
	println(w == h)
}
