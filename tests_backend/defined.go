package main

import "fmt"

type Text string
type MoreText Text
type Flag bool
type Word int16
type Row [4]Word
type Copy Row

var global = Row{0: -10, 3: 32767}

func get(a Row, b Text) (Word, MoreText) {
	a[3]++
	return a[3], MoreText(b + "!")
}

func show(x Word, y MoreText) {
	fmt.Println(x, y, y[0], len(y))
}

func main() {
	x := Copy(global)
	x[1] = 4
	x[2] += x[0]
	a := Row(x)
	fmt.Println(x, a == global, global)
	s := Text("字")
	show(get(a, s))
	n, msg := get(a, s+s)
	msg = MoreText(s + Text(msg))
	fmt.Println(n, n>>18, uint64(n), msg[1:])
	var yes Flag = true
	if yes {
		for i, ch := range msg {
			println(i, ch)
		}
	}
}
