// Windows-only APIs and UTF-16 file names in the test's private directory.
package main

import (
	"fmt"
	"os"
	"path/filepath"
	"syscall"
)

func main() {
	name := "檔案 🦊.txt"
	units, err := syscall.UTF16FromString(name)
	if err != nil || units[len(units)-1] != 0 {
		panic("UTF-16 conversion failed")
	}
	if syscall.UTF16ToString(units) != name {
		panic("UTF-16 round trip failed")
	}
	_, err = syscall.UTF16FromString("bad\x00path")
	if err == nil {
		panic("embedded NUL accepted")
	}
	if os.PathSeparator != '\\' || filepath.VolumeName("C:\\demo") != "C:" {
		panic("unexpected target")
	}
	data := []byte("windows\n原生\x00")
	if err := os.WriteFile(name, data, 0600); err != nil {
		panic(err)
	}
	got, err := os.ReadFile(name)
	if err != nil || string(got) != string(data) {
		panic("file read failed")
	}
	if err := os.Remove(name); err != nil {
		panic(err)
	}
	fmt.Println(filepath.Join("C:\\demo", "..", name), len(units), len(got))
}
