package main

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"encoding/xml"
	"fmt"
	"image"
	"os"
	"path"
	"sort"
	"strings"
)

func main() {
	var obj map[string]int
	err := json.Unmarshal([]byte(`{"alpha":1,"beta":2}`), &obj)
	if err != nil {
		panic(err)
	}
	println(obj["alpha"], obj["beta"], len(obj))
	err = json.Unmarshal([]byte(`{"alpha":"wrong","gamma":3}`), &obj)
	println(err != nil, obj["gamma"], len(obj))
	var msg string
	err = xml.Unmarshal([]byte("<item>蘋果</item>"), &msg)
	println(msg, err == nil)
	var number uint32
	err = binary.Read(bytes.NewReader([]byte{1, 2, 3, 4}), binary.BigEndian, &number)
	println(err == nil, number)
	p := image.Point{Y: 7, X: 3}
	println(p.X, p.Y, p.Add(image.Pt(-1, -2)).String())
	buf := &bytes.Buffer{}
	buf.WriteString("go")
	println(buf.String())
	parts := []string{"root", "子", "file"}
	println(path.Join(parts...))
	extra := append(parts, parts...)
	fmt.Println(strings.Join(extra, "|"), os.Args[1])
	var x any = 17
	fmt.Println(x, 0.1+0.2, 0x1.8p+2)
	println(sort.Search(10, func(i int) bool { return i > 4 }))
	twice := func(n int) int { return n * 2 }
	println(twice(21), func(v int) int { return v - 1 }(5))
}
