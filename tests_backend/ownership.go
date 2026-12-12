package main

var global string

func save(x string) string {
	prev := global
	global = x
	return prev
}

func copyTwice(s string) (string, string) {
	return s, s
}

func main() {
	s := "abc"
	val := s + "d"
	x, y := copyTwice(val)
	save(val)
	y, x = x, y
	println(save(x+y), y, x)
	x, x = copyTwice(global)
	copyTwice(y + s)
	println(x, y, global, global[3])
	for i := 0; i < 100; i++ {
		next := x + y
		x = next
	}
	println(len(x), x[401])
}
