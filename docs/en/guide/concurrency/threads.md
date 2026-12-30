## Threads and parallel loops

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#threads) · [All chapters](../../doc.md)

`parallel for` distributes loop iterations across cores. Each iteration may change its own `nums[i]`, where `i` is the loop index, or its `x` in a `for *x` loop. It can also contribute to a reduction using `+=`, `lo = math.min(lo, x)` or `hi = math.max(hi, x)`. The compiler combines partial results after the loop. A minimum or maximum includes the initial value, so an empty loop leaves it unchanged. You can swap the arguments of `min` and `max`. Avoid reading the accumulator in another expression or mixing reduction kinds on the same accumulator.

```k run
import "std:fmt"

fun heavy(i: int) -> int {
    t := 0
    for k in 0..100 {
        t += (i * k) % 7
    }
    return t
}

fun main() {
    nums: list[int]
    for i in 0..10000 {
        nums.push(0)
    }
    parallel for i in 0..nums.len {
        nums[i] = heavy(i)
    }
    total := 0
    parallel for x in &nums {
        total += x
    }
    fmt.println("{total}")
}
```

**Expected compile error**

```k error
fun main() {
    nums: list[int] = {1, 2, 3}
    parallel for i in 1..nums.len {
        nums[i] = nums[i - 1]
    }
}
```

Use `thread f(x)` to start a dedicated operating system thread. As with a task, `t.wait()` retrieves the result. If you drop the handle without waiting, its cleanup waits for the thread.

```k run
import "std:fmt"
import "std:thread"

fun part_sum(nums: list[int]) -> int {
    t := 0
    for x in &nums {
        t += x
    }
    return t
}

fun main() {
    ts: list[thread[int]]
    for k in 0..4 {
        chunk: list[int]
        for i in 0..100 {
            chunk.push(k * 100 + i)
        }
        ts.push(thread part_sum(chunk))   // the thread takes ownership of chunk
    }
    total := 0
    for t in *ts {
        total += t.wait()
    }
    fmt.println("{total}")
}
```
