package main

import "log/syslog"

func main() {
	var w syslog.Writer
	println(w.Close() == nil)
}
