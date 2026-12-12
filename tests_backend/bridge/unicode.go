package main

import (
	"errors"
	"strconv"
)

func main() {
	first := errors.New("巢狀\x00🙃\xff")
	message := first.Error()
	println(len(message), message)
	_, err := strconv.Atoi("１２錯")
	println(err.Error())
	panic("資料界限 " + message)
}
