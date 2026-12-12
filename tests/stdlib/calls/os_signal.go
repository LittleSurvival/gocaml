package main

import "os/signal"
import "os" // helper

func main() {
	println(signal.Ignored(os.Kill))
}
