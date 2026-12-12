// Type-check each generated package independently without executing it.
package main

import (
	"bufio"
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"go/types"
	"os"
)

// Report two independent facts about a program that go/types accepted. This
// preserves the raw acceptance result. The driver accounts for compiler limits
// and reference disagreements separately from matching rejections.
func classify(file *ast.File, info *types.Info) string {
	status := "ok"
	ast.Inspect(file, func(node ast.Node) bool {
		switch n := node.(type) {
		case *ast.BinaryExpr:
			if n.Op == token.SHL || n.Op == token.SHR {
				// Go 1.22 spec, Operators. go/types 1.22.12 can accept a
				// typed boolean or string constant here. The right operand
				// must be an integer or an untyped constant fitting uint.
				if rhs, ok := info.TypeOf(n.Y).Underlying().(*types.Basic); ok &&
					rhs.Info()&(types.IsInteger|types.IsUntyped) == 0 {
					status = "ok:noninteger-shift"
				}
			}
		case *ast.ArrayType:
			if a, ok := info.TypeOf(n).(*types.Array); ok && a.Len() > 4096 {
				status = "ok:large-array"
			}
		}
		return true
	})
	return status
}

func main() {
	stdin := bufio.NewScanner(os.Stdin)
	conf := types.Config{GoVersion: "go1.22", Sizes: types.SizesFor("gc", "amd64")}
	for stdin.Scan() {
		files := token.NewFileSet()
		file, err := parser.ParseFile(files, "case.go", stdin.Text(), 0)
		if err != nil {
			fmt.Fprintln(os.Stderr, stdin.Text(), err)
			os.Exit(2)
		}
		info := &types.Info{Types: make(map[ast.Expr]types.TypeAndValue)}
		_, err = conf.Check("p", files, []*ast.File{file}, info)
		if err == nil {
			fmt.Println(classify(file, info))
		} else {
			fmt.Printf("%q\n", err.Error())
		}
	}
	if err := stdin.Err(); err != nil {
		panic(err)
	}
}
