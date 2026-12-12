package main

import "crypto/tls"

func main() {
	println(tls.VersionName(tls.VersionTLS13), tls.CipherSuiteName(tls.TLS_AES_128_GCM_SHA256))
}
