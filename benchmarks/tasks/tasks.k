import "std:fmt"
import "std:time"

const N = 100000

fun answer(i: int, out: &chan[int]) {
    out.send(i % 7)
}

fun fanout() -> int {
    out := chan[int](N)
    for i in 0..N {
        task answer(i, &out)
    }
    sum := 0
    for _ in 0..N {
        sum += out.recv() or -1
    }
    return sum
}

fun pong(request: &chan[int], reply: &chan[int]) {
    for _ in 0..N {
        value := request.recv() or -1
        reply.send(value + 1)
    }
}

fun ping(result: &chan[int]) {
    request := chan[int](1)
    reply := chan[int](1)
    task pong(&request, &reply)
    value := 0
    for _ in 0..N {
        request.send(value)
        value = reply.recv() or -1
    }
    result.send(value)
}

fun pingpong() -> int {
    result := chan[int](1)
    task ping(&result)
    return result.recv() or -1
}

fun main() {
    for round in 0..5 {
        start := time.now()
        total := fanout()
        elapsed := time.now() - start
        assert(total == 299995)
        fmt.println("fanout {round} {elapsed} {total}")

        start = time.now()
        value := pingpong()
        elapsed = time.now() - start
        assert(value == N)
        fmt.println("pingpong {round} {elapsed} {value}")
    }
}
