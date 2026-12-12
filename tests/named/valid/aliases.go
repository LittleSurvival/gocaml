package main

type (
	Key    uint16
	ID     = Key
	Number = uint16
	Pair   = [2]ID
)

func use(k Key) ID { return k }

func main() {
	var n Number = 17
	var k ID = Key(n)
	a := Pair{use(k), k + 1}
	var b [2]Key = a
	println(b[0], b[1], a == b, n == uint16(k))
}
