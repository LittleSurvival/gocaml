package main

import "image/png"
import "strings" // helper

func main() {
	cfg, err := png.DecodeConfig(strings.NewReader("invalid"))
	println(cfg.Width, cfg.Height, err != nil)
}
