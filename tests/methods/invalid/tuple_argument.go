package main

type Row int

func (Row) Set(key string, value int) {}
func pair() (string, bool)            { return "k", true }

func main() { Row(0).Set(pair()) }
