package main

import "fmt"

type Queue []int

func (q Queue) Empty() bool { return len(q) == 0 }

func (q Queue) Replace(x int) {
	q[0] = x
	q = q[1:]
	q[0]++
}

func (q Queue) Push(x int) Queue { return append(q, x) }

func main() {
	var q Queue
	fmt.Println(q == nil, q.Empty())
	q = make(Queue, 2, 3)
	q.Replace(7)
	grown := Queue.Push(q, 9)
	fmt.Println(q, len(q), q[:3], grown, Queue.Empty(grown))
}
