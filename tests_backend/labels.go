package main

import "fmt"

func main() {
	total := 0
Outer:
	for i := 0; i < 7; i++ {
	Dispatch:
		switch i {
		case 0, 2:
			for j, r := range "a界c" {
				switch j {
				case 1:
					if i == 0 {
						break Dispatch
					}
					continue Outer
				default:
					total += int(r)
				}
			}
		case 1:
			continue
		case 4:
			for range 3 {
				switch {
				case i > 2:
					break Outer
				}
			}
		default:
			total++
			break
		}
		fmt.Println(i, total)
	}
	fmt.Println(total)
Runes:
	for pos, r := range "ab界d" {
		for j := 0; j < 2; j++ {
			switch r {
			case 'a':
				continue Runes
			case '界':
				break Runes
			default:
				fmt.Println(pos, j)
			}
		}
	}
}
