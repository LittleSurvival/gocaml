package main

import "image/jpeg"
import "strings" // helper

func main() {
	cfg, err := jpeg.DecodeConfig(strings.NewReader("invalid"))
	println(cfg.Width, cfg.Height, err != nil)
}
