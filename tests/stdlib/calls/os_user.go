package main

import "os/user"

func main() {
	println(user.UnknownUserError("example").Error())
}
