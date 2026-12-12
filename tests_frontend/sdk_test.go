package main

import (
	"bufio"
	"bytes"
	"encoding/hex"
	"encoding/json"
	"errors"
	"go/ast"
	"go/parser"
	"go/token"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"runtime"
	"strconv"
	"strings"
	"testing"
)

// Audit function coverage against the selected source files, independently
// of the export-data importer and the generated TSV. Methods are separate.
func inventory(t *testing.T, cgo, target string) (map[string]bool, int) {
	cmd := exec.Command(filepath.Join(runtime.GOROOT(), "bin", "go"), "list", "-json", target)
	cmd.Dir = filepath.Join(runtime.GOROOT(), "src")
	cmd.Env = append(os.Environ(), "GOOS="+runtime.GOOS, "GOARCH=amd64", "CGO_ENABLED="+cgo, "GO111MODULE=off")
	output, err := cmd.Output()
	if err != nil {
		t.Fatal(err)
	}
	dec := json.NewDecoder(bytes.NewReader(output))
	decls := make(map[string]bool)
	builtins := 0
	for {
		var pkg struct {
			ImportPath, Dir   string
			GoFiles, CgoFiles []string
		}
		if err := dec.Decode(&pkg); err == io.EOF {
			break
		} else if err != nil {
			t.Fatal(err)
		}
		if strings.Contains("/"+pkg.ImportPath+"/", "/internal/") || strings.HasPrefix(pkg.ImportPath, "vendor/") {
			continue
		}
		for _, name := range append(pkg.GoFiles, pkg.CgoFiles...) {
			file, err := parser.ParseFile(token.NewFileSet(), filepath.Join(pkg.Dir, name), nil, parser.SkipObjectResolution)
			if err != nil {
				t.Fatal(err)
			}
			for _, decl := range file.Decls {
				fn, ok := decl.(*ast.FuncDecl)
				if !ok || fn.Recv != nil || !fn.Name.IsExported() {
					continue
				}
				if pkg.ImportPath == "unsafe" {
					builtins++
					continue
				}
				key := "F:" + pkg.ImportPath + "." + fn.Name.Name
				decls[key] = fn.Type.TypeParams != nil
				if _, ok := functions[key]; !decls[key] && !ok {
					t.Errorf("missing %s", key)
				}
			}
		}
	}
	return decls, builtins
}

func TestFunctionInventory(t *testing.T) {
	decls, builtins := inventory(t, "0", "std")
	extra, _ := inventory(t, "1", "runtime/cgo")
	if generic, ok := extra["F:runtime/cgo.NewHandle"]; !ok || generic || len(extra) != 1 {
		t.Fatalf("unexpected cgo declarations: %v", extra)
	}
	generic := make(map[string]int)
	for name, isGeneric := range decls {
		if isGeneric {
			generic[name] = 0
		}
	}
	ordinary := len(decls) - len(generic)
	for key := range functions {
		if _, ok := extra[key]; ok {
			continue
		}
		base, _, instance := strings.Cut(key, "#")
		if g, ok := decls[base]; !ok || g != instance {
			t.Errorf("binding without matching SDK declaration: %s", key)
		} else if instance {
			generic[base]++
		}
	}
	specialized := 0
	for name, n := range generic {
		if n > 0 {
			specialized++
		} else {
			t.Errorf("missing specializations for %s", name)
		}
		if strings.HasSuffix(name, "Func") && n != 11 {
			t.Errorf("expected 11 integer callback variants for %s, found %d", name, n)
		}
	}
	t.Logf("public functions: %d ordinary, %d/%d generic APIs with fixed instances, %d unsafe builtins excluded, %d optional cgo functions",
		ordinary, specialized, len(generic), builtins, len(extra))
	if specialized != 42 || len(functions)-ordinary-len(extra) != 519 {
		t.Fatal("unexpected fixed generic coverage")
	}
}

func TestTypeFor(t *testing.T) {
	for _, value := range []any{false, int(0), int8(0), int16(0), int32(0), int64(0),
		uint(0), uint8(0), uint16(0), uint32(0), uint64(0), uintptr(0),
		float32(0), float64(0), complex64(0), complex128(0), ""} {
		want := reflect.TypeOf(value)
		fn, ok := functions["F:reflect.TypeFor#"+want.Name()]
		if !ok || fn.Call(nil)[0].Interface() != want {
			t.Fatalf("reflect.TypeFor[%s] returned the wrong type or was missing", want)
		}
	}
}

func TestOnce(t *testing.T) {
	sentinel := errors.New("cached error")
	for _, test := range []struct {
		name string
		want []any
	}{
		{"sync.OnceValue#func()(int)", []any{17}},
		{"sync.OnceValue#func()(int64)", []any{int64(1 << 50)}},
		{"sync.OnceValues#func()(int,error)", []any{19, sentinel}},
		{"sync.OnceValues#func()(int,int)", []any{23, 29}},
	} {
		t.Run(test.name, func(t *testing.T) {
			constructor, ok := functions["F:"+test.name]
			if !ok {
				t.Fatal("missing SDK binding")
			}
			calls := 0
			callback := reflect.MakeFunc(constructor.Type().In(0), func([]reflect.Value) []reflect.Value {
				calls++
				results := make([]reflect.Value, len(test.want))
				for i, x := range test.want {
					results[i] = reflect.ValueOf(x)
				}
				return results
			})
			once := constructor.Call([]reflect.Value{callback})[0]
			if calls != 0 {
				t.Fatal("constructor ran the callback eagerly")
			}
			for i := 0; i < 3; i++ {
				result := once.Call(nil)
				if calls != 1 || len(result) != len(test.want) {
					t.Fatalf("callback executed %d times, returned %d values", calls, len(result))
				}
				for j, x := range result {
					if x.Interface() != test.want[j] {
						t.Fatalf("call %d, result %d = %v, want %v", i, j, x, test.want[j])
					}
				}
			}
		})
	}
}

// Exercise real reflect.Values. A catalog entry alone does not demonstrate
// that the compiled binding exists or has the expected calling convention.
func TestBindings(t *testing.T) {
	call := func(name string, args ...any) []reflect.Value {
		t.Helper()
		fn, ok := functions["F:"+name]
		if !ok {
			t.Fatalf("missing function %s", name)
		}
		var values []reflect.Value
		for _, arg := range args {
			values = append(values, reflect.ValueOf(arg))
		}
		return fn.Call(values)
	}
	if call("strings.ToUpper", "a")[0].String() != "A" ||
		!variables["V:os.Stdout"].CanSet() || nativeTypes["time.Time"].Name() != "Time" ||
		nativeTypes["unsafe.Pointer"] == nil {
		t.Fatal("ordinary SDK bindings")
	}
	if runtime.GOOS == "windows" {
		result := call("syscall.UTF16FromString", "a台🦊")
		if !result[1].IsNil() || !reflect.DeepEqual(result[0].Interface(), []uint16{97, 0x53f0, 0xd83e, 0xdd8a, 0}) ||
			call("syscall.UTF16ToString", result[0].Interface())[0].String() != "a台🦊" ||
			call("syscall.UTF16FromString", "a\x00b")[1].IsNil() {
			t.Fatal("Windows UTF-16 conversion bindings")
		}
	}
	if call("cmp.Compare#float64", 1.25, 3.0)[0].Int() != -1 ||
		call("cmp.Compare#float32", float32(2.5), float32(1.75))[0].Int() != 1 ||
		!call("cmp.Less#uint8", uint8(3), uint8(4))[0].Bool() ||
		call("cmp.Or#string", "", "yes", "no")[0].String() != "yes" {
		t.Fatal("cmp instantiation")
	}
	// The only valid result for N(1) is zero, irrespective of the seed.
	for _, one := range []any{int(1), int8(1), int16(1), int32(1), int64(1),
		uint(1), uint8(1), uint16(1), uint32(1), uint64(1), uintptr(1)} {
		typ := reflect.TypeOf(one)
		got := call("math/rand/v2.N#"+typ.Name(), one)
		if len(got) != 1 || got[0].Type() != typ || !got[0].IsZero() {
			t.Fatalf("math/rand/v2.N[%s](1) = %v", typ, got)
		}
	}
	values := []int{7, 3, 3}
	call("slices.Sort#[]int", values)
	if !reflect.DeepEqual(values, []int{3, 3, 7}) {
		t.Fatal("slice mutation was lost")
	}
	result := call("slices.BinarySearch#[]int", values, 7)
	if result[0].Int() != 2 || !result[1].Bool() {
		t.Fatal("binary search result")
	}
	joined := call("slices.Concat#[]string", []string{"a"}, []string{"b", "c"})
	if !reflect.DeepEqual(joined[0].Interface(), []string{"a", "b", "c"}) {
		t.Fatal("variadic concatenation")
	}
	src := map[string][]string{"x": {"y"}}
	dst := call("maps.Clone#map[string][]string", src)[0].Interface().(map[string][]string)
	delete(dst, "x")
	if len(src) != 1 {
		t.Fatal("clone aliases its input map")
	}
	call("maps.Copy#map[string][]string", dst, src)
	if !reflect.DeepEqual(dst, src) || !call("maps.Equal#map[string]int",
		map[string]int{"a": 1}, map[string]int{"a": 1})[0].Bool() {
		t.Fatal("map copy or comparison")
	}
	if _, found := functions["F:maps.Equal#map[string][]string"]; found {
		t.Fatal("slice values cannot be compared")
	}
	x, y := []float32{2.5, -1}, []float64{3, 1.25}
	call("slices.Sort#[]float32", x)
	call("slices.Sort#[]float64", y)
	if x[0] != -1 || y[0] != 1.25 || call("slices.Max#[]float64", y)[0].Float() != 3 {
		t.Fatal("float slice specialization")
	}
	less := func(a, b int) int { return a - b }
	call("slices.SortFunc#[]int", values, func(a, b int) int { return b - a })
	if values[0] != 7 || call("slices.MinFunc#[]int", values, less)[0].Int() != 3 ||
		!call("slices.EqualFunc#[]int", values, []int{7, 3, 3}, func(a, b int) bool { return a == b })[0].Bool() {
		t.Fatal("slice callback")
	}
	match := call("slices.BinarySearchFunc#[]int", []int{1, 2}, 2, less)
	if !match[1].Bool() || match[0].Int() != 1 {
		t.Fatal("binary search callback")
	}
	m := map[int32]int32{2: 4, 3: 9}
	call("maps.DeleteFunc#map[int32]int32", m, func(k, v int32) bool { return k == 2 && v == 4 })
	if !call("maps.EqualFunc#map[int32]int32", m, map[int32]int32{3: 9},
		func(x, y int32) bool { return x == y })[0].Bool() {
		t.Fatal("map callbacks")
	}
}

func TestCgoHandle(t *testing.T) {
	f, ok := functions["F:runtime/cgo.NewHandle"]
	if !ok {
		t.Fatal("missing runtime/cgo.NewHandle")
	}
	value := f.Call([]reflect.Value{reflect.ValueOf("go")})[0]
	if value.Type() != nativeTypes["runtime/cgo.Handle"] || value.Uint() == 0 {
		t.Fatal("unexpected cgo handle type or value")
	}
	handle := value.Interface().(interface {
		Value() any
		Delete()
	})
	if handle.Value() != "go" {
		t.Fatal("cgo handle lost the original object")
	}
	handle.Delete()
	defer func() {
		if recover() == nil {
			t.Fatal("deleted cgo handle still accessible")
		}
	}()
	handle.Value()
}

func readCatalog(t *testing.T, path string, extra bool) (map[string]bool, map[string]int, map[string]int) {
	file, err := os.Open(path)
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	width := map[string]int{"P": 3, "T": 4, "C": 4, "V": 3, "F": 5, "M": 6, "D": 4, "I": 3, "A": 4, "O": 4}
	rows := make(map[string]bool)
	count := make(map[string]int)
	generic := make(map[string]int)
	scan := bufio.NewScanner(file)
	for scan.Scan() {
		row := scan.Text()
		fields := strings.Split(row, "\t")
		kind := fields[0]
		if rows[row] || len(fields) != width[kind] {
			t.Fatalf("duplicate or malformed row %q", row)
		}
		if strings.Contains(row, "runtime/cgo") != extra {
			t.Fatalf("misplaced row %q in %s", row, path)
		}
		rows[row] = true
		count[kind]++
		if kind == "A" || kind == "O" {
			typ := nativeTypes[fields[1]]
			if typ == nil {
				t.Fatalf("missing native type for %q", row)
			}
			if kind == "A" {
				if fields[2] != strconv.Itoa(int(typ.Size())) || fields[3] != strconv.Itoa(typ.Align()) {
					t.Errorf("native layout %s size=%d align=%d differs from %q", typ, typ.Size(), typ.Align(), row)
				}
			} else {
				f, ok := typ.FieldByName(fields[2])
				if !ok || len(f.Index) != 1 || fields[3] != strconv.Itoa(int(f.Offset)) {
					t.Errorf("expected direct field with offset %d for %q", f.Offset, row)
				}
			}
		}
		if kind == "F" {
			fn, ok := functions["F:"+fields[1]]
			if !ok {
				t.Fatalf("unbound function %s", fields[1])
			}
			params := func(s string) int {
				if s == "" {
					return 0
				}
				return strings.Count(s, "|") + 1
			}
			sig := fn.Type()
			if sig.NumIn() != params(fields[2]) || sig.NumOut() != params(fields[3]) ||
				sig.IsVariadic() != (fields[4] == "1") {
				t.Fatalf("inconsistent type %s for %q", sig, row)
			}
			if base, _, ok := strings.Cut(fields[1], "#"); ok {
				generic[base]++
			}
		}
	}
	if err := scan.Err(); err != nil {
		t.Fatal(err)
	}
	return rows, count, generic
}

func TestCatalog(t *testing.T) {
	rows, count, generic := readCatalog(t, "catalog.tsv", false)
	extra, optional, _ := readCatalog(t, "catalog-cgo.tsv", true)
	for _, row := range []string{
		"P\truntime/cgo\tcgo", "T\truntime/cgo.Handle\tuintptr\t",
		"F\truntime/cgo.NewHandle\tany\truntime/cgo.Handle\t0",
		"M\truntime/cgo.Handle\tValue\t\tany\t0", "M\truntime/cgo.Handle\tDelete\t\t\t0",
	} {
		if !extra[row] {
			t.Fatalf("missing optional SDK row %q", row)
		}
	}
	if optional["P"] != 1 || optional["F"] != 1 || optional["T"] != 2 || len(extra) != 10 {
		t.Fatalf("unexpected cgo catalog %v", optional)
	}
	for _, row := range []string{
		"P\tio/fs\tfs", "T\tos.FileMode\tuint32\tio/fs.FileMode",
		"C\tmath.MaxUint64\tuntyped int\t18446744073709551615",
		"C\tos.DevNull\tuntyped string\t" + hex.EncodeToString([]byte(os.DevNull)),
		"C\truntime.GOOS\tstring\t" + hex.EncodeToString([]byte(runtime.GOOS)),
		"C\truntime.GOARCH\tstring\t616d643634",
		"F\tbytes.Runes\t[]uint8\t[]int32\t0", "F\tfmt.Println\t[]any\tint|error\t1",
		"M\t*bytes.Buffer\tRead\t[]uint8\tint|error\t0", "I\t*bytes.Buffer\tio.Reader",
		"I\tio.ReadCloser\tio.Reader", "I\t*io/fs.PathError\terror",
		"I\tencoding/binary.bigEndian\tencoding/binary.ByteOrder",
		"D\tnet/http.Response\tStatusCode\tint", "D\tnet/url.URL\tPath\tstring",
		"A\ttime.Duration\t8\t8", "A\tunsafe.Pointer\t8\t8",
		"O\tnet/http.Response\tStatusCode\t16", "O\tnet/url.URL\tScheme\t0",
		"F\tcmp.Or#int\t[]int\tint\t1", "F\tslices.Sort#[]int\t[]int\t\t0",
		"F\tslices.Concat#[]int\t[][]int\t[]int\t1",
		"F\tmath/rand/v2.N#uintptr\tuintptr\tuintptr\t0",
		"F\tslices.SortFunc#[]int\t[]int|func(int,int)(int)\t\t0",
		"F\tslices.BinarySearchFunc#[]int32\t[]int32|int32|func(int32,int32)(int)\tint|bool\t0",
		"F\tmaps.DeleteFunc#map[int]int\tmap[int]int|func(int,int)(bool)\t\t0",
		"F\tmaps.EqualFunc#map[uint]uint\tmap[uint]uint|map[uint]uint|func(uint,uint)(bool)\tbool\t0",
		"F\treflect.TypeFor#int\t\treflect.Type\t0",
		"F\tsync.OnceValue#func()(int)\tfunc()(int)\tfunc()(int)\t0",
		"F\tsync.OnceValue#func()(int64)\tfunc()(int64)\tfunc()(int64)\t0",
		"F\tsync.OnceValues#func()(int,error)\tfunc()(int,error)\tfunc()(int,error)\t0",
		"F\tsync.OnceValues#func()(int,int)\tfunc()(int,int)\tfunc()(int,int)\t0",
	} {
		if !rows[row] {
			t.Fatalf("missing SDK row %q", row)
		}
	}
	instances := 0
	for _, size := range generic {
		instances += size
	}
	ordinary := count["F"] - instances
	t.Logf("catalog %v, %d ordinary functions, %d generic functions, %d instances; optional cgo %v",
		count, ordinary, len(generic), instances, optional)
	expected := map[string]int{"linux": 1766, "windows": 1767}
	if ordinary != expected[runtime.GOOS] || count["P"] != 162 || count["F"]+optional["F"] != len(functions) ||
		count["V"]+optional["V"] != len(variables) || count["T"]+optional["T"] != len(nativeTypes) {
		t.Fatal("unexpected SDK coverage")
	}
}
