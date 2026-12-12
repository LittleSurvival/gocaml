package main

func handle(x int) int {
    switch x {
    case 0: return 100
    case 1: return 42
    default: panic("bad value")
    }
}
func main(){ println(handle(0), handle(1)) }
