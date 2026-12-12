package main

import "fmt"

type (
    Entry = byte
    Data = [size]Entry
)
const size = 5
func read(data Data, i int) Entry { return data[i] }

func main() {
    type Word = uint16
    type Other = Data
    x := Other{0:1, size-1:2}
    var y [5]uint8 = Data(x)
    var n Word = 250
    fmt.Println(n+Word(read(y,0)), x == y, y)
}
