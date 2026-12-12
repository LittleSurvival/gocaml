package main

func ping(x int) int { print(x); return x }

func main() {
    const limit = min(1<<80, 5, -3)
    const name = max("alpha", "beta", "beta")
    println(limit, name)
    s := "hello 世界"
    println(s[:], s[1:], s[0:5], s[2:2], s[6:9])
    println(min(ping(6),ping(3),ping(1)),max(ping(5),ping(4)))
    var k uint64 = 7
    println(max(k, 1<<63), min(int8(-3), 7), max(s, "hi"), min(s))
}
