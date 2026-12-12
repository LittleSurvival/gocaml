package main

import "testing/slogtest"
import "io"       // helper
import "log/slog" // helper

var callbacks int

func results() []map[string]any {
	callbacks++
	return nil
}

func main() {
	err := slogtest.TestHandler(slog.NewJSONHandler(io.Discard, nil), results)
	println(callbacks, err != nil)
	if err != nil {
		println(err.Error())
	}
}
