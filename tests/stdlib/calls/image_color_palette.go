package main

import "image/color/palette"

func main() {
	println(palette.WebSafe[0].RGBA())
}
