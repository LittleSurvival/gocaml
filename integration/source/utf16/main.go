package main

import u "unicode/utf16"

func inspectRunes(input []rune) {
	encoded := u.Encode(input)
	appended := []uint16{7}
	for _, r := range input {
		hi, lo := u.EncodeRune(r)
		println(r, u.IsSurrogate(r), hi, lo, u.DecodeRune(hi, lo))
		appended = u.AppendRune(appended, r)
	}
	if len(appended) != len(encoded)+1 || appended[0] != 7 {
		panic("AppendRune prefix or length changed")
	}
	for i, unit := range encoded {
		if appended[i+1] != unit {
			panic("AppendRune disagrees with Encode")
		}
	}
	inspectUnits(encoded)
}

func inspectUnits(input []uint16) {
	print("units ", len(input))
	for i, unit := range input {
		print(" ", unit)
		if i > 0 {
			print(":", u.DecodeRune(rune(input[i-1]), rune(unit)))
		}
	}
	println()
	decoded := u.Decode(input)
	print("runes ", len(decoded))
	for _, r := range decoded {
		print(" ", r)
	}
	println()
}

func main() {
	inspectRunes(nil)
	inspectRunes([]rune{
		-2147483648, -1, 0, 0x7f, 0x80, '漢', 0xd7ff, 0xd800, 0xdbff,
		0xdc00, 0xdfff, 0xe000, 0xfffd, 0xffff, 0x10000, '🦊',
		0x10ffff, 0x110000, 2147483647,
	})
	inspectUnits(nil)
	inspectUnits([]uint16{0xd800})
	inspectUnits([]uint16{0xdfff})
	inspectUnits([]uint16{0xd800, 0xdc00, 0xdbff, 0xdfff})
	inspectUnits([]uint16{0xdc00, 0xd800, 'x', 0xd800, 0xdbff, 0xdc01, 0xdfff, 0xd800})
	randomVectors()
}
