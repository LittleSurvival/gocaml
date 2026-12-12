package main

import "net/http/httptest"

func main() {
	r := httptest.NewRecorder()
	n, err := r.WriteString("response")
	println(n, err == nil, r.Result().StatusCode)
}
