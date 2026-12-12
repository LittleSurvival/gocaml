package main

import "database/sql"

func main() {
	db, err := sql.Open("not-a-registered-driver", "")
	println(db == nil, err != nil)
}
