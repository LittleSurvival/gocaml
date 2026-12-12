package main

import "errors"

func main() {
	e := errors.New("not found")
	println(e != nil, e.Error(), errors.Is(e, e), errors.Is(e, nil), errors.Is(nil, nil))
}
