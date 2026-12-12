package main

import "log/slog"

func main() {
	println(slog.Default() != nil, slog.LevelInfo.String())
}
