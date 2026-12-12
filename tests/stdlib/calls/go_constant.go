package main

import "go/constant"

func main() {
	v := constant.MakeInt64(-7)
	println(v.ExactString(), constant.Sign(v))
}
