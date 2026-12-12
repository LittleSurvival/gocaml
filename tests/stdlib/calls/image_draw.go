package main

import "image/draw"
import "image"       // helper
import "image/color" // helper

func main() {
	rect := image.Rect(0, 0, 2, 2)
	dst := image.NewRGBA(rect)
	src := image.NewUniform(color.White)
	draw.Draw(dst, rect, src, image.Pt(0, 0), draw.Src)
	println(dst.At(1, 1).RGBA())
}
