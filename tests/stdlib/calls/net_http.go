package main

import "net/http"

func main() {
	println(http.StatusText(200), http.StatusText(599))
	println(http.DetectContentType([]byte("<html>Hello</html>")))
}
