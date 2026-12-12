package main

type Text string

func (s Text) Wrap(left, right Text) Text {
	s = left + s + right
	return s
}

func (s Text) Runes() int {
	n := 0
	for range s {
		n++
	}
	return n
}

func main() {
	s := Text("漢字")
	x := s.Wrap("[", "]").Wrap("(", ")")
	println(s, x, x.Runes(), len(x), Text.Runes("🦊!"))
}
