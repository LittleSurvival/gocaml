package main

import "runtime/pprof"

func main() {
	profile := pprof.Lookup("goroutine")
	println(profile.Name(), pprof.Lookup("not-a-real-profile") == nil)
}
