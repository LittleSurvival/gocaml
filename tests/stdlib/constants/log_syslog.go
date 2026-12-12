package main

import "log/syslog"

func main() {
	println(syslog.LOG_ERR, syslog.LOG_NOTICE, syslog.LOG_LOCAL0)
}
