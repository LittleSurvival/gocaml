package main

import web "net/http"

func main() {
	const code = web.StatusNotFound
	println(code, web.MethodGet, web.StatusAccepted, web.MethodPost)
}
