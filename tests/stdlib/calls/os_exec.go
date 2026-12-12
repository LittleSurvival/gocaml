package main

import "os/exec"

func main() {
	println(exec.ErrNotFound.Error())
	// Only construct a command. The path bypasses PATH lookup and no process runs.
	cmd := exec.Command("/virtual/tool", "arg")
	println(cmd.Path, cmd.String())
}
