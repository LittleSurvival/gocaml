package main
import "fmt"

func main() {
    var x,y []int
    for a,i := [1]int{},0; i<2; i++ {
        a[0] = i + 20
        if i == 0 {
            x = a[:]
            continue
        }
        y = a[:]
    }
    fmt.Println(x, y)
    for j := range 2 {
        var a [3]int
        a[0] = j
        if j == 0 {
            x = a[:]
        } else {
            y = a[:]
        }
    }
    fmt.Println(x, y)
}
