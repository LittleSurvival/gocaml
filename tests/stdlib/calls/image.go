package main

import "image"

func main() {
	p := image.Pt(-2, 4)
	println(p.String(), p.Add(image.Pt(3, -1)).String())
}
