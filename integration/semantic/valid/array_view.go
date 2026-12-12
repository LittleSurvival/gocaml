package main
import "fmt"

type Pair [2]int
var global = Pair{10, 11}
var v = global[:]
func escape(a Pair) []int {
    x := a[1:]
    a = Pair{42, 43}
    return x
}
func named() (arr Pair, s []int) {
    s = arr[:]
    arr[1] = 8
    return
}
func main(){
    a := Pair{1, 2}
    b := a[:1:2]
    c := append(b, 7)
    c[0] += 4
    fmt.Println(a, b, c, escape(a))
    global = a
    fmt.Println(v, global, v == nil)
    arr, s := named()
    arr[1] = 9
    fmt.Println(arr, s)
    var z [0]byte
    fmt.Println(z[:] == nil, len(z[:]))
}
