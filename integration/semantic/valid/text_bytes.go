package main

import "fmt"

type Text string
type Code rune
type Codes []Code
type Block []byte

func main() {
    text := Text("Go 台灣\x00\xff🎲")
    data := Block(text)
    raw := string(data)
    data[0] = 'g'
    fmt.Println(text, raw, string(data), len(data))
    codes := Codes(text)
    fmt.Println(codes, string(codes), string([]rune{-1,0xd800,0x10ffff,0x110000}))
    codes[0] = '一'
    fmt.Println(Text(codes))
    p := append(Block{1}, text...)
    fmt.Println(copy(p[2:], Text("OK")), p)
    fmt.Println([]byte("") == nil, []rune("") == nil)
}
