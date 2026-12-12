package a

import base "example.org/shared"

var value = base.Next()

func init() { println("a init", value) }

func Score() int { return value + base.Offset }
