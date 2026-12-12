package main

import "crypto/x509"

func main() {
	pool := x509.NewCertPool()
	println(pool.AppendCertsFromPEM([]byte("not a certificate")))
}
