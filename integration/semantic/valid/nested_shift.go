package main
func display(n uint) {
    println(n, 1<<(1<<n), 1<<(2<<n), 1<<(1<<n + 1), 1<<(-(1<<n)))
}
func main() {
    display(1)
    display(63)
    display(64)
    n := uint(63)
    println(1<<('a'<<n), 1>>(1<<n))
}
