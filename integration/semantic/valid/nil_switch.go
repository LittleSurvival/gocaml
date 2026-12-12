package main
func main() {
    var s []int
    switch s {
    case nil: println("nil")
    default: panic("not nil")
    }
    s = []int{}
    switch s { case nil: panic("empty is not nil") }
}
