package main

import "database/sql/driver"

func main() {
	println(driver.IsValue("x"), driver.IsValue(int64(3)), driver.IsValue(int16(2)))
}
