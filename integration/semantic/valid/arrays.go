package main
import "fmt"

const N = 4
var base = [N]uint8{1:3, 5, 4}
func rotate(a [N]byte) [N]byte {
    a[0], a[1], a[2], a[3] = a[3], a[0], a[1], a[2]
    return a
}
func main() {
    a := rotate(base)
    const n = len(a)
    const m = cap([2]int{})
    for i, x := range a {
        a[(i+1)%n] ^= x
    }
    fmt.Println(base, rotate(a), a == base, m)
    z := [0]int{}
    fmt.Println(z, z == [...]int{}, len(z))
}
