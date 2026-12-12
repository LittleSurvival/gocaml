package shared

var count = seed()

func seed() int {
	println("shared variables")
	return 1
}

func init() {
	println("shared init a", count)
	count += 10
}

func hidden() int { return count }
