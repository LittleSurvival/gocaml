package main

var root = []int{5, 6}

func index() int      { return 0 }
func value() int      { return 17 }
func fromCall() []int { return []int{8, 9} }

func main() {
	a := make([]int, 3)
	b := a[:]
	for i := range a {
		a[i] = i
		a[i] += 2
		b[i]++
		println(a[i])
	}
	a[1] = value()
	a[index()] += value()
	println(a[0], a[1], root[0], fromCall()[1])
	// The descriptor must stay live until the second parallel store.
	a = []int{33}
	a, a[0] = nil, 44
	println(a == nil)
	root[0], root = 7, nil
	println(root == nil)
	c := make([]bool, 2)
	c[0] = true
	c[1] = c[0]
	println(c[0], c[1])
}
