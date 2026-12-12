package main

func encode(x int64) {
	s := string(x)
	println(len(s), s)
}

func main() {
	println(string(1<<511), string(-1<<80), string(0xffffffffffffffff))
	encode(-1)
	encode(0)
	encode(0x7f)
	encode(0x80)
	encode(0x7ff)
	encode(0x800)
	encode(0xd800)
	encode(0xdfff)
	encode(0xffff)
	encode(0x10000)
	encode(0x10ffff)
	encode(0x110000)
	encode(1 << 32)
	s := "\x00é界🐈\uFFFD\xff\x80\xc0\xaf\xe0\x80\x80\xed\xa0\x80\xf4\x90\x80\x80\xf0\x90"
	for i, r := range s {
		println(i, r)
		if r == 0 {
			continue
		}
		s = ""
	}

	// Hash both the encoding and the decoded result for every scalar,
	// including invalid surrogate code points.
	var digest uint64
	for r := rune(0); r <= 0x10ffff; r++ {
		encoded := string(r)
		for j := 0; j < len(encoded); j++ {
			digest = digest*131 + uint64(encoded[j])
		}
		for _, decoded := range encoded {
			digest = digest*131 + uint64(decoded)
		}
	}
	println(digest)
}
