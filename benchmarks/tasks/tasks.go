package main

import (
	"fmt"
	"time"
)

const n = 100000

func fanout() int {
	out := make(chan int, n)
	for i := 0; i < n; i++ {
		go func(i int) { out <- i % 7 }(i)
	}
	sum := 0
	for i := 0; i < n; i++ {
		sum += <-out
	}
	return sum
}

func pingpong() int {
	result := make(chan int, 1)
	go func() {
		request, reply := make(chan int, 1), make(chan int, 1)
		go func() {
			for i := 0; i < n; i++ {
				reply <- (<-request) + 1
			}
		}()
		value := 0
		for i := 0; i < n; i++ {
			request <- value
			value = <-reply
		}
		result <- value
	}()
	return <-result
}

func main() {
	for round := 0; round < 5; round++ {
		start := time.Now()
		sum := fanout()
		elapsed := time.Since(start).Nanoseconds()
		if sum != 299995 {
			panic("wrong sum")
		}
		fmt.Println("fanout", round, elapsed, sum)
		start = time.Now()
		value := pingpong()
		elapsed = time.Since(start).Nanoseconds()
		if value != n {
			panic("wrong count")
		}
		fmt.Println("pingpong", round, elapsed, value)
	}
}
