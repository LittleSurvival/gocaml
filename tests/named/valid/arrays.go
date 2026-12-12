package main

type Row [3]int
type Line Row

func changed(a Row) Row {
	a[1]++
	return a
}

func main() {
	a := Row{1, 2, 3}
	b := changed(a)
	var raw [3]int = a
	var c Row = raw
	d := Line(c)
	println(len(a), cap(a), a == raw, a != b, a == Row(d))
	println(a[1], b[1], c[1], d[1])
	for i, x := range b {
		println(i, x)
	}
}
