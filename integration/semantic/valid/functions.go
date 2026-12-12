package main

import "fmt"

var x = f()
var y = 3
const (
    low = iota + 1
    mid
    high
)

func init() { x += 2 }

func f() int { return y + 4 }
func split(n int) (q, r int) {
    q, r = n/3, n%3
    return
}
func sum(x, y int) int { return x + y }
func main() {
    fmt.Println(split(x))
    fmt.Println(sum(split(7)))
    var acc int
    for i := range 6 {
        if i == low { continue }
        acc += i*high - mid
    }
    fmt.Println(acc, x, y)
}
