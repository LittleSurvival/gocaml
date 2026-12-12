package main

type Size int
type Width = Size
type Span = Width
type Height Size

func (x Span) Twice() Width    { return x * 2 }
func (x Size) Next() Size      { return x + 1 }
func (x Height) Twice() Height { return x * 3 }

func main() {
	var w Width = 4
	println(w.Twice(), Size(3).Twice(), Span.Next(w), Width.Twice(w))
	println(Height(w).Twice(), Span(Height(w)).Twice().Next())
}
