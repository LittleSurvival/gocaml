package main

type Counter int

func (c Counter) Read() (c Counter) { return c }

func main() {}
