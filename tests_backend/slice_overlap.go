package main

// Compare all 41,405 pairs of full-slice and simple-slice windows
// on a 12-element backing array, with and without growth.
func main() {
	var h uint64
	for lo := 0; lo <= 12; lo++ {
		for hi := lo; hi <= 12; hi++ {
			for lim := hi; lim <= 12; lim++ {
				for start := 0; start <= 12; start++ {
					for stop := start; stop <= 12; stop++ {
						a := []int16{0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11}
						b, c := a[lo:hi:lim], a[start:stop]
						dst := append(b, c...)
						k := copy(c, dst)
						if len(dst) > 0 {
							dst[0] += int16(k)
						}
						clear(b)
						for _, v := range a {
							h = h*33 + uint64(v)
						}
						for _, v := range dst {
							h = h*33 + uint64(v)
						}
					}
				}
			}
		}
	}
	println(h)
}
