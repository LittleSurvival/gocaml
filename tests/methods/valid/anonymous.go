package main

type Marker int

func marker(n int) Marker {
	print(n)
	return Marker(n)
}

func (Marker) Code() int        { return 7 }
func (_ Marker) Echo(x int) int { return x }
func (Marker) Log()             { println("called") }

func main() {
	marker(1).Log()
	println(marker(2).Code(), marker(3).Echo(4))
	println(Marker.Code(marker(5)), Marker.Echo(marker(6), 8))
}
