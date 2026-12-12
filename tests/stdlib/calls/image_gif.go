package main

import "image/gif"
import "strings" // helper

func main() {
	cfg, err := gif.DecodeConfig(strings.NewReader("invalid"))
	println(cfg.Width, cfg.Height, err != nil)
}
