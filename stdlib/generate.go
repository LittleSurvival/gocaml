//go:build ignore

// Generate the native linux/amd64 or windows/amd64 SDK metadata and bindings.
// Run with go run stdlib/generate.go OUTDIR. The only input is GOROOT's std.
package main

import (
	"bytes"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"go/constant"
	"go/importer"
	"go/token"
	"go/types"
	"io"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"sort"
	"strconv"
	"strings"
)

func check(err error) {
	if err != nil {
		log.Fatal(err)
	}
}

// Use the same export files for every import in a configuration. In
// particular, importer.Default would not respect the requested CGO setting.
func packages(cgo string) []*types.Package {
	root := runtime.GOROOT()
	cmd := exec.Command(filepath.Join(root, "bin", "go"), "list", "-export", "-json", "std")
	cmd.Dir = filepath.Join(root, "src")
	cmd.Env = append(os.Environ(), "GOOS="+runtime.GOOS, "GOARCH=amd64", "GOAMD64=v1", "CGO_ENABLED="+cgo,
		"GOWORK=off", "GOENV=off", "GOFLAGS=", "GO111MODULE=off", "GOTOOLCHAIN=local")
	cmd.Stderr = os.Stderr
	data, err := cmd.Output()
	check(err)
	dec := json.NewDecoder(bytes.NewReader(data))
	exports := make(map[string]string)
	var paths []string
	for {
		var p struct {
			ImportPath, Export, Name string
			Standard, Goroot         bool
		}
		if err := dec.Decode(&p); err == io.EOF {
			break
		} else {
			check(err)
		}
		if !p.Standard || !p.Goroot {
			log.Fatalf("non-standard package in std: %s", p.ImportPath)
		}
		path := p.ImportPath
		exports[path] = p.Export
		if p.Name != "main" && !strings.HasPrefix(path, "cmd/") &&
			!strings.Contains("/"+path+"/", "/internal/") && !strings.HasPrefix(path, "vendor/") {
			paths = append(paths, path)
		}
	}
	sort.Strings(paths)
	imp := importer.ForCompiler(token.NewFileSet(), "gc", func(path string) (io.ReadCloser, error) {
		return os.Open(exports[path])
	})
	var pkgs []*types.Package
	for _, path := range paths {
		pkg, err := imp.Import(path)
		check(err)
		pkgs = append(pkgs, pkg)
	}
	return pkgs
}

// Native identities use import paths, never the local names assigned in
// exports.go. Encoded type names cannot contain TSV or parameter separators.
func canonical(t types.Type) string {
	switch t := types.Unalias(t).(type) {
	case *types.Basic:
		if t.Kind() == types.UnsafePointer {
			return "unsafe.Pointer"
		}
		return types.Typ[t.Kind()].Name()
	case *types.Named:
		name := t.Obj().Name()
		if p := t.Obj().Pkg(); p != nil {
			name = p.Path() + "." + name
		}
		if args := t.TypeArgs(); args.Len() != 0 {
			var names []string
			for i := 0; i < args.Len(); i++ {
				names = append(names, canonical(args.At(i)))
			}
			name += "[" + strings.Join(names, ",") + "]"
		}
		return name
	case *types.Pointer:
		return "*" + canonical(t.Elem())
	case *types.Slice:
		return "[]" + canonical(t.Elem())
	case *types.Array:
		return fmt.Sprintf("[%d]%s", t.Len(), canonical(t.Elem()))
	case *types.Map:
		return "map[" + canonical(t.Key()) + "]" + canonical(t.Elem())
	case *types.Chan:
		return map[types.ChanDir]string{types.SendRecv: "chan ", types.SendOnly: "chan<- ",
			types.RecvOnly: "<-chan "}[t.Dir()] + canonical(t.Elem())
	case *types.Interface:
		if t.Empty() {
			return "any"
		}
	case *types.Signature:
		args := tuple(t.Params())
		if t.Variadic() {
			i := len(args) - 1
			args[i] = "..." + strings.TrimPrefix(args[i], "[]")
		}
		return "func(" + strings.Join(args, ",") + ")(" + strings.Join(tuple(t.Results()), ",") + ")"
	}
	return strings.NewReplacer("|", "%7C", "\t", "%09", "\n", "%0A", "\r", "%0D").
		Replace(types.TypeString(t, nil))
}

func underlying(t types.Type) string {
	switch t.Underlying().(type) {
	case *types.Struct:
		return "struct"
	case *types.Interface:
		return "interface"
	case *types.Signature:
		return "func"
	default:
		return canonical(t.Underlying())
	}
}

func tuple(t *types.Tuple) []string {
	names := make([]string, t.Len())
	for i := range names {
		names[i] = canonical(t.At(i).Type())
	}
	return names
}

func signature(s *types.Signature) string {
	variadic := "0"
	if s.Variadic() {
		variadic = "1"
	}
	return strings.Join(tuple(s.Params()), "|") + "\t" +
		strings.Join(tuple(s.Results()), "|") + "\t" + variadic
}

type namedType struct {
	name string
	typ  types.Type
}

type binding struct {
	path, expr string
}

type catalog struct {
	rows map[string]bool
	refs map[string]binding
}

func (c catalog) add(fields ...string) string {
	row := strings.Join(fields, "\t")
	c.rows[row] = true
	return row
}

// A closed set of generic instantiations keeps the archive independent of
// user input. Check constraints with the SDK signature, and derive the ABI
// from the substitution rather than duplicating signatures here.
func (c catalog) instances(path, name string, fn *types.Signature) {
	add := func(args ...types.Type) {
		instance, err := types.Instantiate(nil, fn, args, true)
		check(err)
		s := instance.(*types.Signature)
		// TypeFor has no value arguments. Its explicit type parameter
		// selects the instance in place of the first actual argument.
		first := args[0]
		if s.Params().Len() != 0 {
			first = s.Params().At(0).Type()
		}
		if s.Variadic() && s.Params().Len() == 1 {
			first = first.(*types.Slice).Elem()
		}
		key := path + "." + name + "#" + canonical(first)
		names := make([]string, len(args))
		for i, t := range args {
			names[i] = canonical(t)
		}
		c.refs[c.add("F", key, signature(s))] = binding{path, name + "[" + strings.Join(names, ",") + "]"}
	}
	integers := []types.BasicKind{types.Int, types.Int8, types.Int16, types.Int32, types.Int64,
		types.Uint, types.Uint8, types.Uint16, types.Uint32, types.Uint64, types.Uintptr}
	switch path {
	case "reflect":
		if name == "TypeFor" {
			for _, kind := range append(integers, types.Bool, types.String, types.Float32,
				types.Float64, types.Complex64, types.Complex128) {
				add(types.Typ[kind])
			}
		}
	case "sync":
		switch name {
		case "OnceValue":
			add(types.Typ[types.Int])
			add(types.Typ[types.Int64])
		case "OnceValues":
			add(types.Typ[types.Int], types.Universe.Lookup("error").Type())
			add(types.Typ[types.Int], types.Typ[types.Int])
		}
	case "cmp", "slices", "math/rand/v2":
		for _, kind := range append(integers, types.Bool, types.String, types.Float32, types.Float64) {
			elem := types.Typ[kind]
			if path == "math/rand/v2" {
				if name == "N" && elem.Info()&types.IsInteger != 0 {
					add(elem)
				}
				continue
			}
			if path == "cmp" {
				if name == "Or" || (name == "Less" || name == "Compare") && kind != types.Bool {
					add(elem)
				}
				continue
			}
			// Binary callbacks have one concrete element type on both
			// sides, so the first slice determines all type parameters.
			slice := types.NewSlice(elem)
			if strings.HasSuffix(name, "Func") {
				if elem.Info()&types.IsInteger == 0 {
					continue
				}
				switch name {
				case "EqualFunc", "CompareFunc":
					add(slice, slice, elem, elem)
				case "BinarySearchFunc":
					add(slice, elem, elem)
				case "IndexFunc", "ContainsFunc", "DeleteFunc", "CompactFunc",
					"SortFunc", "SortStableFunc", "IsSortedFunc", "MinFunc", "MaxFunc":
					add(slice, elem)
				}
				continue
			}
			switch name {
			case "Sort", "Min", "Max", "Compare", "BinarySearch", "IsSorted":
				if kind == types.Bool {
					continue
				}
			case "Reverse", "Contains", "Index", "Equal", "Clone", "Compact", "Delete",
				"Concat", "Clip", "Insert", "Replace", "Grow":
			default:
				continue
			}
			add(slice, elem)
		}
	case "maps":
		if name == "DeleteFunc" || name == "EqualFunc" {
			for _, kind := range integers {
				elem := types.Typ[kind]
				m := types.NewMap(elem, elem)
				if name == "DeleteFunc" {
					add(m, elem, elem)
				} else {
					add(m, m, elem, elem, elem)
				}
			}
			return
		}
		str, integer := types.Typ[types.String], types.Typ[types.Int]
		for _, k := range []types.Type{str, integer} {
			for _, v := range []types.Type{str, integer, types.Typ[types.Bool],
				types.NewSlice(str), types.NewSlice(types.Typ[types.Uint8])} {
				m := types.NewMap(k, v)
				switch name {
				case "Clone":
					add(m, k, v)
				case "Equal", "Copy":
					if name == "Copy" || types.Comparable(v) {
						add(m, m, k, v)
					}
				}
			}
		}
	}
}

// Collect candidate names through embedded fields, including unexported
// embeddings. Go's selector rules decide which promoted names are visible,
// rejecting ambiguous ones or those shadowed by methods.
func (c catalog) fields(name string, t types.Type) {
	seen := make(map[*types.Struct]bool)
	var visit func(types.Type)
	visit = func(typ types.Type) {
		if ptr, ok := types.Unalias(typ).(*types.Pointer); ok {
			typ = ptr.Elem()
		}
		st, ok := typ.Underlying().(*types.Struct)
		if !ok || seen[st] {
			return
		}
		seen[st] = true
		for i := 0; i < st.NumFields(); i++ {
			f := st.Field(i)
			if f.Exported() {
				obj, _, _ := types.LookupFieldOrMethod(t, true, nil, f.Name())
				if field, ok := obj.(*types.Var); ok {
					c.add("D", name, f.Name(), canonical(field.Type()))
				}
			}
			if f.Embedded() {
				visit(f.Type())
			}
		}
	}
	visit(t)
}

// Include hidden fields and padding when calculating the displacement,
// but publish only direct public fields that also have a D entry.
func (c catalog) layout(sizes types.Sizes, name string, typ types.Type) {
	size, align := sizes.Sizeof(typ), sizes.Alignof(typ)
	if size >= 0 && align > 0 {
		c.add("A", name, strconv.FormatInt(size, 10), strconv.FormatInt(align, 10))
	}
	st, ok := typ.Underlying().(*types.Struct)
	if !ok {
		return
	}
	fields := make([]*types.Var, st.NumFields())
	for i := range fields {
		fields[i] = st.Field(i)
	}
	for i, offset := range sizes.Offsetsof(fields) {
		if f := fields[i]; offset >= 0 && f.Exported() {
			c.add("O", name, f.Name(), strconv.FormatInt(offset, 10))
		}
	}
}

func inspect(cgo string) catalog {
	c := catalog{make(map[string]bool), make(map[string]binding)}
	sizes := types.SizesFor("gc", "amd64")
	var receivers []namedType
	interfaces := []namedType{{"error", types.Universe.Lookup("error").Type()}}
	for _, pkg := range packages(cgo) {
		path := pkg.Path()
		c.add("P", path, pkg.Name())
		scope := pkg.Scope()
		for _, name := range scope.Names() {
			obj := scope.Lookup(name)
			if !obj.Exported() {
				continue
			}
			full := path + "." + name
			t := obj.Type()
			switch obj := obj.(type) {
			case *types.Const:
				v := obj.Val()
				value := v.ExactString()
				if v.Kind() == constant.String {
					value = hex.EncodeToString([]byte(constant.StringVal(v)))
				}
				c.add("C", full, canonical(t), value)
			case *types.Var:
				c.refs[c.add("V", full, canonical(t))] = binding{path, name}
				// Exported values such as binary.BigEndian have unexported
				// concrete types. Their methods are accessible to callers,
				// but the type names must stay hidden from source code.
				if n, ok := types.Unalias(t).(*types.Named); ok && !n.Obj().Exported() {
					receivers = append(receivers, namedType{canonical(t), t})
				}
			case *types.Func:
				s := t.(*types.Signature)
				if s.TypeParams().Len() == 0 {
					c.refs[c.add("F", full, signature(s))] = binding{path, name}
				} else {
					c.instances(path, name, s)
				}
			case *types.TypeName:
				if n, ok := types.Unalias(t).(*types.Named); ok && n.TypeParams().Len() > n.TypeArgs().Len() {
					continue
				}
				if iface, ok := t.Underlying().(*types.Interface); ok {
					if !iface.IsMethodSet() {
						continue // constraint-only interface, no reflect.Type
					}
					if !iface.Empty() {
						interfaces = append(interfaces, namedType{full, t})
					}
				}
				alias := ""
				if obj.IsAlias() {
					alias = canonical(t)
				}
				c.refs[c.add("T", full, underlying(t), alias)] = binding{path, name}
				c.fields(full, t)
				c.layout(sizes, full, t)
				receivers = append(receivers, namedType{full, t}, namedType{"*" + full, types.NewPointer(t)})
			}
		}
	}
	for _, recv := range receivers {
		methods := types.NewMethodSet(recv.typ)
		for i := 0; i < methods.Len(); i++ {
			m := methods.At(i)
			if m.Obj().Exported() {
				c.add("M", recv.name, m.Obj().Name(), signature(m.Type().(*types.Signature)))
			}
		}
		for _, iface := range interfaces {
			if types.Implements(recv.typ, iface.typ.Underlying().(*types.Interface)) {
				c.add("I", recv.name, iface.name)
			}
		}
	}
	return c
}

// Require identical signatures and method relationships in both builds.
// runtime/cgo exists only in the archive build and needs an opt-in catalog.
func partition(a, b catalog) (common, cgo []string) {
	var differences []string
	for row := range a.rows {
		if b.rows[row] {
			common = append(common, row)
		} else {
			differences = append(differences, "only CGO_ENABLED=0: "+row)
		}
	}
	for row := range b.rows {
		if !a.rows[row] {
			owner := strings.TrimPrefix(strings.SplitN(row, "\t", 3)[1], "*")
			if owner == "runtime/cgo" || strings.HasPrefix(owner, "runtime/cgo.") {
				cgo = append(cgo, row)
			} else {
				differences = append(differences, "only CGO_ENABLED=1: "+row)
			}
		}
	}
	sort.Strings(differences)
	for _, diff := range differences {
		log.Print(diff)
	}
	sort.Strings(common)
	sort.Strings(cgo)
	return common, cgo
}

func bindings(rows []string, c catalog) []byte {
	var out bytes.Buffer
	fmt.Fprintln(&out, "// Code generated by stdlib/generate.go. DO NOT EDIT.")
	fmt.Fprintln(&out, "package main\n\nimport (")
	aliases := map[string]string{"reflect": "reflect"}
	for _, row := range rows {
		if ref, ok := c.refs[row]; ok && aliases[ref.path] == "" {
			aliases[ref.path] = "pkg" + strconv.Itoa(len(aliases))
		}
	}
	for _, row := range rows {
		if strings.HasPrefix(row, "P\t") {
			path := strings.Split(row, "\t")[1]
			alias := aliases[path]
			if alias == "" {
				alias = "_"
			}
			fmt.Fprintf(&out, "\t%s %q\n", alias, path)
		}
	}
	fmt.Fprintln(&out, ")")
	for _, group := range []struct{ kind, variable, valueType, format string }{
		{"F", "functions", "Value", "reflect.ValueOf(%s)"},
		{"V", "variables", "Value", "reflect.ValueOf(&%s).Elem()"},
		{"T", "nativeTypes", "Type", "reflect.TypeOf((*%s)(nil)).Elem()"},
	} {
		fmt.Fprintf(&out, "\nvar %s = map[string]reflect.%s{\n", group.variable, group.valueType)
		for _, row := range rows {
			if !strings.HasPrefix(row, group.kind+"\t") {
				continue
			}
			target := c.refs[row]
			key := strings.Split(row, "\t")[1]
			ref := aliases[target.path] + "." + target.expr
			if group.kind != "T" {
				key = group.kind + ":" + key
			}
			fmt.Fprintf(&out, "\t%q: %s,\n", key, fmt.Sprintf(group.format, ref))
		}
		fmt.Fprintln(&out, "}")
	}
	return out.Bytes()
}

func main() {
	log.SetFlags(0)
	if len(os.Args) != 2 {
		log.Fatal("usage: go run stdlib/generate.go OUTDIR")
	}
	// Match the native Go archive. Even identical package names can expose
	// different constants, field layouts and functions on the two platforms.
	if runtime.Version() != "go1.22.12" || runtime.GOARCH != "amd64" ||
		(runtime.GOOS != "linux" && runtime.GOOS != "windows") {
		log.Fatalf("SDK requires Go 1.22.12 on linux/amd64 or windows/amd64, got %s %s/%s",
			runtime.Version(), runtime.GOOS, runtime.GOARCH)
	}
	dir := os.Args[1]
	check(os.MkdirAll(dir, 0755))
	base := inspect("0")
	archive := inspect("1")
	rows, optional := partition(base, archive)
	check(os.WriteFile(filepath.Join(dir, "catalog.tsv"), []byte(strings.Join(rows, "\n")+"\n"), 0644))
	check(os.WriteFile(filepath.Join(dir, "catalog-cgo.tsv"), []byte(strings.Join(optional, "\n")+"\n"), 0644))
	check(os.WriteFile(filepath.Join(dir, "exports.go"), bindings(append(rows, optional...), archive), 0644))
}
