package main

type Name string
type Code int32

func main() {
	var prefix Name = "λ"
	s := prefix + "Go"
	s += Name(Code(33))
	var n Name = s[2:]
	println(s, len(s), s[0], n, s > "Go", s == Name(string(s)))
	for i, c := range s {
		println(i, c)
	}
}
