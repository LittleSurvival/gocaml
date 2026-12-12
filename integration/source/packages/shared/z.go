package shared

const Offset = 7

func init() {
	println("shared init z", count)
	count += 100
}

func Read() int { return hidden() }

func Next() int {
	count++
	return count
}
