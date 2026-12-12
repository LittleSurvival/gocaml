package main

type Text struct {
	data  string
	count int
}

type Block [2]int

func (t Text) Extend(s string) Text {
	t.data += s
	t.count++
	return t
}

func (t Text) Split() (string, int) { return t.data[1:], t.count }
func (a Block) Window() []int       { return a[:] }

func main() {
	t := Text{"root", 1}
	for i := 0; i < 5000; i++ {
		tmp := Text.Extend(t, "a").Extend("b")
		s, n := tmp.Split()
		if s != "ootab" || n != 3 {
			panic("text")
		}
	}
	b := Block{5, 7}
	x := b.Window()
	y := Block.Window(b)
	x[0]++
	y[1]++
	println(t.data, x[0], x[1], y[0], y[1], b[0], b[1])
}
