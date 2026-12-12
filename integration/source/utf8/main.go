package main

import u "unicode/utf8"

func inspectBytes(input []byte) {
	s := string(input)
	println(len(input), u.Valid(input), u.ValidString(s), u.RuneCount(input), u.RuneCountInString(s))
	// Split at every byte, including the middle of a multibyte character.
	for i := 0; i <= len(input); i++ {
		first, n := u.DecodeRune(input[i:])
		r, width := u.DecodeRuneInString(s[i:])
		if r != first || width != n {
			panic("forward decode differs")
		}
		last, m := u.DecodeLastRune(input[:i])
		back, size := u.DecodeLastRuneInString(s[:i])
		if back != last || size != m {
			panic("reverse decode differs")
		}
		println(u.FullRune(input[i:]), u.FullRuneInString(s[i:]), first, n, last, m)
	}
}

func inspectRune(r rune) {
	buf := make([]byte, u.UTFMax)
	n := u.EncodeRune(buf, r)
	appended := u.AppendRune([]byte{7}, r)
	if len(appended) != n+1 || appended[0] != 7 {
		panic("AppendRune changed prefix or length")
	}
	print(r, " ", u.ValidRune(r), " ", u.RuneLen(r), " ", n)
	for i := 0; i < n; i++ {
		if buf[i] != appended[i+1] {
			panic("AppendRune disagrees with EncodeRune")
		}
		print(" ", buf[i])
	}
	println()
}

func main() {
	println(u.RuneError, u.RuneSelf, u.MaxRune, u.UTFMax)
	inspectBytes(nil)
	for i := 0; i < 256; i++ {
		b := byte(i)
		println(i, u.RuneStart(b))
		inspectBytes([]byte{b})
	}
	inspectBytes([]byte("a\x00ß漢🦊\uFFFD"))
	inspectBytes([]byte("\xc0\x80\xe0\x80\xaf\xf0\x80\x80\x80"))
	inspectBytes([]byte("\xed\xa0\x80\xed\xbf\xbf\xf4\x90\x80\x80"))
	inspectBytes([]byte("\xc2\x80\xe0\xa0\x80\xed\x9f\xbf\xf4\x8f\xbf\xbf"))
	inspectBytes([]byte("\xe2\x82\xf0\x9f\xa6"))
	for _, r := range []rune{
		-2147483648, -1, 0, 0x7f, 0x80, 0x7ff, 0x800, 0xd7ff, 0xd800,
		0xdfff, 0xe000, 0xfffd, 0xffff, 0x10000, 0x10ffff, 0x110000, 2147483647,
	} {
		inspectRune(r)
	}
	randomVectors()
}
