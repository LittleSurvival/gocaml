package main

type State struct{ n int }

func get() State { return State{} }

func main() { get().n = 7 }
