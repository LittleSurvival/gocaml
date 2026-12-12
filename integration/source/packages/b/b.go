package b

import "example.org/shared"

var value = shared.Next()

func init() { println("b init", value) }

func Score() int { return value * shared.Offset }
