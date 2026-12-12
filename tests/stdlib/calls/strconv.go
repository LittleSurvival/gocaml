package main

import conv "strconv"

func main() {
	n, err := conv.Atoi("-741")
	println(n, err == nil, conv.Itoa(n))
	u, err := conv.ParseUint("ffffffffffffffff", 16, 64)
	println(u, err == nil, conv.FormatUint(u, 2))
	_, err = conv.ParseInt("128", 10, 8)
	println(err != nil)
}
