package main

import "net/textproto"

func main() {
	println(textproto.CanonicalMIMEHeaderKey("x-mY-header"), textproto.TrimString(" X  "))
}
