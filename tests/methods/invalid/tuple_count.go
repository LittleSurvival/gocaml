package main

type Row int

func (Row) Read() (int, int) { return 1, 2 }

func main() {
	x := Row(0).Read()
	println(x)
}
