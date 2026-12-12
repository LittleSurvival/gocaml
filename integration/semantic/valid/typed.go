package main

func main() {
    var n uint8 = 3
    var x int8 = -1 << n
    var b uint16 = 1 << (n+6)
    println(x, b, ^uint8(2), byte(255), string('好'), "é"[1])
    min := int8(-128)
    println(min / int8(-1), min % int8(-1))
}
