// Generate a deterministic token stream with go/scanner as a lexical oracle.
// Run from the repository root with tests_frontend/differential.sh.
package main

import (
	"bufio"
	"fmt"
	"go/scanner"
	"go/token"
	"math/big"
	"math/rand"
	"os"
	"strconv"
	"strings"
)

func main() {
	words := strings.Fields("δ2 数字 x _ alpha _٣ 0 0x_DAD 0b0_0 0o123 0123 0_10 1_000_000 1234567890123456789012345678901234567890")
	words = append(words, "'本'", "'\\xff'", "'\\377'", "'\\''", "'\\U0001F638'", "\"\\x80\\377\\u0080\\U0001F638\"", "\"\"", "\x60raw\r\nstring\x60")
	for tok := token.ADD; tok <= token.TILDE; tok++ {
		if tok.IsOperator() || tok.IsKeyword() || tok == token.TILDE {
			words = append(words, tok.String())
		}
	}
	gaps := []string{" ", "\n", "\t", " /****/ ", " /* 🌴\n*/ ", " // end\r\n", "\r\n", "\n\n"}
	rng := rand.New(rand.NewSource(122))
	var input strings.Builder
	input.WriteString("\ufeff")
	for i := 0; i < 20000; i++ {
		input.WriteString(gaps[rng.Intn(len(gaps))])
		input.WriteString(words[rng.Intn(len(words))])
	}
	for _, lit := range strings.Fields("1. .5 0.99 00_9.0 08e1 3_0.1_2E-0_2 0x.8p0 0X_1.fp+10 0x1P1 0x1.p-1_0") {
		input.WriteString("\n" + lit)
	}
	buf := []byte(input.String())
	if err := os.WriteFile(os.Args[1], buf, 0600); err != nil {
		panic(err)
	}
	var s scanner.Scanner
	f := token.NewFileSet().AddFile("test.go", -1, len(buf))
	s.Init(f, buf, nil, 0)
	out := bufio.NewWriter(os.Stdout)
	for {
		p, tok, lit := s.Scan()
		if tok == token.EOF {
			break
		}
		value := tok.String()
		switch tok {
		case token.IDENT:
			value = "id:" + lit
		case token.INT:
			z, ok := new(big.Int).SetString(lit, 0)
			if !ok {
				panic(lit)
			}
			value = "int:" + z.String()
		case token.FLOAT:
			value = "float:" + lit
		case token.CHAR:
			r, _, _, err := strconv.UnquoteChar(lit[1:], '\'')
			if err != nil {
				panic(err)
			}
			value = "rune:" + strconv.Itoa(int(r))
		case token.STRING:
			raw, err := strconv.Unquote(lit)
			if err != nil {
				panic(err)
			}
			value = "str:" + raw
		}
		pos := f.Position(p)
		fmt.Fprintf(out, "%d:%d %x\n", pos.Line, pos.Column, value)
	}
	if s.ErrorCount != 0 {
		panic(s.ErrorCount)
	}
	if err := out.Flush(); err != nil {
		panic(err)
	}
}
