package main

type Width int
type Height int

func (w Width) Double() Width { return w * 2 }

func main() { println(Width.Double(Height(2))) }
