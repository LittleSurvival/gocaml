package main

import "image/png"

func main() {
	println(png.DefaultCompression, png.NoCompression, png.BestSpeed, png.BestCompression)
}
