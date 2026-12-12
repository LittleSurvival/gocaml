package main

import "fmt"

func main() {
	var first, previous, last []int
	var checkpoint string
Loop:
	for buf, i := [2]int{1, 2}, 0; i < 10000; i++ {
		buf[0]++
		if i == 0 {
			first = buf[:]
		}
		previous, last = last, buf[:]
		for j := range 3 {
			name := string('a'+rune(j)) + "!"
			temporary := append(buf[:], i, j)
			switch j {
			case 0:
				checkpoint = name
				continue
			case 1:
				switch {
				case temporary[2] == 9999:
					break Loop
				default:
					continue Loop
				}
			}
		}
		panic("unreachable")
	}
	fmt.Println(first, previous, last, checkpoint)
}
