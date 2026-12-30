## Tasks and channels

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#tasks) · [All chapters](../../doc.md)

Write `task f(x)` to start a function and continue immediately. Like a goroutine in Go, a task can exchange values over channels. Both features are built into Kontur. A task that waits only in its own body can suspend without a private stack. A task that waits deeper in the call chain uses a stack. Workers run tasks across cores, so a task may resume on a different worker after a wait. Long computations yield at loop checks after about 10 ms. The program waits for outstanding tasks before exiting.

```k run
import "std:fmt"

fun worker(id: int, jobs: &chan[int], out: &chan[int]) {
    for n in &jobs {                      // drain the channel until it is closed and empty
        out.send(n * n)
    }
}

fun main() {
    jobs := chan[int](16)                // room for 16 values
    out := chan[int](16)
    for id in 0..3 {
        task worker(id, &jobs, &out)
    }
    for n in 1..=5 {
        jobs.send(n)
    }
    jobs.close()
    total := 0
    for _ in 0..5 {
        total += out.recv() or 0
    }
    fmt.println("sum of squares: {total}")
}
```

- `chan[T](n)` has room for `n` values. `send(x)` transfers ownership of `x` and can wait for space. `recv()` returns `T?` and yields `none` when the channel is closed and empty. Call `close()` when done. Use `try_recv()` to poll without blocking a game loop.
- `chan[T](0)` has no buffer. Each `send` waits for a matching `recv` and vice versa. Once a send completes, the receiver has taken the value. A buffered channel lets the sender continue as long as there is space.

An unbuffered channel needs the native task scheduler to transfer control between tasks.

```k run native requires=An unbuffered channel needs the native task scheduler to transfer control between tasks.
import "std:fmt"

fun taker(ball: &chan[string], said: &chan[string]) {
    b := ball.recv() or ""
    said.send("caught {b}")
}

fun main() {
    ball := chan[string](0)
    said := chan[string](1)
    task taker(&ball, &said)
    ball.send("ball")                      // waits until taker receives it
    fmt.println(said.recv() or "")
}
```
- Tasks take ownership of values passed by value. Numbers are copied. Channels, mutexes and atomics are shared. A task cannot access mutable globals.
- If `main` is waiting on a channel and no task can make progress, the runtime reports a deadlock.

The compiler checks nested types too. You can transfer an entire list of owned strings. If a record contains a raw pointer, the compiler identifies the field that prevents you from sending the record to a task, thread or channel. The same restriction applies to a result returned by `wait()`.

**Expected compile error**

```k error
struct Packet {
    address: ptr[int]
}

fun main() {
    queue := chan[list[Packet]](1)
    queue.close()
}
```

**Expected compile error**

```k error
seen := 0

fun work(x: int) {
    seen += x
}

fun main() {
    task work(1)
}
```

### Two tasks

Both computations start before the first `wait()`. The result is 25. For work this small, scheduling tasks usually costs more than the multiplications themselves. See the [task benchmarks](https://github.com/aamorous/Kontur/tree/main/benchmarks/tasks) to compare larger workloads in Kontur, Go, Java, Elixir and Gleam.

```k run id=two-squares
import "std:fmt"

fun square(n: int) -> int = n * n

fun main() {
    left := task square(3)
    right := task square(4)
    fmt.println(left.wait() + right.wait())
}
```

### Task results

For a function that returns `T`, `h := task f(x)` creates a handle of type `task[T]`. Call `h.wait()` once to retrieve its result. Use `h.ready()` to check without waiting, for example when loading game assets between frames.

```k run
import "std:fmt"

fun sum_part(k: int) -> int {
    t := 0
    for i in 0..1000 {
        t += i * k
    }
    return t
}

fun main() {
    parts: list[task[int]]
    for k in 1..=4 {
        parts.push(task sum_part(k))
    }
    total := 0
    for p in *parts {
        total += p.wait()
    }
    fmt.println("{total}")
}
```

**Expected compile error**

```k error
fun sq(x: int) -> int {
    return x * x
}

fun main() {
    task sq(3)
}
```

### select

A `select` waits on multiple channels and takes a ready case. `after(seconds)` supplies a channel that receives `true` after the delay. Include `default` to continue immediately if nothing is ready.

```k run
import "std:fmt"

fun main() {
    inbox := chan[string](4)
    inbox.send("hello")
    for round in 0..2 {
        select {
        case msg := inbox.recv():
            fmt.println("received: {msg or "-"}")
        case after(0.05):
            fmt.println("timed out")
        }
    }
}
```

### group

A `group { }` waits for every task started inside it before the block exits. For tasks returning `void or string`, the group also returns `void or string`. Handle the result, which is `ok` if all tasks succeeded or `fail message` for the first error.

```k run
import "std:fmt"

fun load(name: string) -> void or string {         // the task owns its argument
    if name == "sound" {
        return fail "missing file {name}.ogg"
    }
    return ok
}

fun main() {
    pending := group {
        task load("level")
        task load("sound")
    }
    switch reason in pending {
    case ok:
        fmt.println("all assets loaded")
    case fail:
        fmt.println(reason)
    }
}
```

Use `group(timeout: 2.0) { }` to set a deadline. When time runs out or one task fails, the others see `task.stopping()` and can exit voluntarily. The group still waits for all of them. Each task decides whether a timeout should yield `fail message` or `ok`.

```k run
import "std:fmt"
import "std:time"

fun load_chunk(n: int) -> void or string {
    for step in 0..n * 10 {
        if task.stopping() {
            return fail "chunk {n}: timed out"
        }
        time.sleep(0.01)
    }
    return ok
}

fun main() {
    pending := group(timeout: 0.15) {
        task load_chunk(1)               // 0.1 seconds, within the deadline
        task load_chunk(5)               // 0.5 seconds, past the deadline
    }
    switch reason in pending {
    case ok:
        fmt.println("all assets loaded")
    case fail:
        fmt.println(reason)
    }
}
```

- Outside a group task, `task.stopping()` is always `false`. Nested groups receive the outer group's stop request.
- The first failure requests cancellation even for groups without a deadline.
- Cancellation interrupts waits. A pending `recv` returns `none`, a blocked `send` keeps the value from being sent, and `time.sleep` and socket waits finish immediately. A request handler can therefore stop waiting on a disconnected client. A nested `group` and `h.wait()` still wait for their tasks.

### Mutexes and atomics

Use `mutex[T]` to protect a shared value and `atomic[int]` for atomic updates to an integer. A write lock, `lock *m { }`, grants exclusive access for the duration of the block. The lock is released automatically and references to the protected value cannot escape.

```k run
import "std:fmt"

struct Stats {
    hits: int
    names: list[string]
}

fun work(id: int, stats: &mutex[Stats], count: &atomic[int]) {
    lock *stats {                          // stats now refers to the protected value
        stats.hits += 1
        stats.names.push("task")
    }
    count.add(1)                          // one atomic update without a lock
}

fun main() {
    stats := mutex[Stats]({})
    count := atomic[int](0)
    group {
        for i in 0..8 {
            task work(i, &stats, &count)
        }
    }
    lock *stats {
        fmt.println("{stats.hits} {stats.names.len} {count.load()}")
    }
}
```

- Waiting on a channel or a task inside `lock` causes a panic because it would keep the mutex locked.
- Locking the same mutex again inside its own `lock` causes a panic.
- `atomic[T]` supports integers and `bool`. Its operations include `load`, `store`, `add`, `swap` and `compare_swap`.

Use `lock &stats` to let several readers access the same value at once. A writer waits until the readers leave, then gains exclusive access. The rules about blocking and locking the same mutex twice apply to both kinds of lock.

Native execution with threads.

```k run native id=lock-readers requires=Native execution with threads.
import "std:fmt"

struct Counters {
    visits: int
}

fun visits(stats: &mutex[Counters]) -> int {
    lock current := &stats {
        return current.visits
    }
}

fun main() {
    stats := mutex[Counters]({})
    lock *stats {
        stats.visits += 1
    }
    fmt.println(visits(&stats))
}
```

The shorter `lock &stats { ... }` gives the same read access. The compiler rejects attempts to mutate a field, move it out or pass it through `*`. Copy anything you need after the block. To write, leave the read block and check the condition again under a write lock.

### Read-only shared data

Use `shared[T]` for data you load once and read on many cores, such as levels, assets and lookup tables. Each task or thread holds a reference to the same data. The last holder frees it. Access fields as with `box`, for example `lv.tiles` and `lv.name`. A shared value works wherever a read-only borrow of `T` is expected. Since no one can modify it, reads need no lock.

```k run
import "std:fmt"

struct Tile {
    kind: int
    height: int
}

struct Level {
    name: string
    tiles: list[Tile]
}

fun count_kind(lv: &shared[Level], kind: int, out: &chan[int]) {
    n := 0
    for t in &lv.tiles {
        if t.kind == kind {
            n += 1
        }
    }
    out.send(n)
}

fun total(lv: &Level) -> int {           // shared[Level] can be read as a Level
    s := 0
    for t in &lv.tiles {
        s += t.height
    }
    return s
}

fun main() {
    l := Level{name: "factory"}
    for i in 0..300 {
        l.tiles.push(Tile{kind: i % 3, height: i})
    }
    lv := shared[Level](l)              // ownership of l moves into lv
    out := chan[int](3)
    for k in 0..3 {
        task count_kind(&lv, k, &out)
    }
    n := 0
    for k in 0..3 {
        n += out.recv() or 0
    }
    fmt.println("{lv.name}: {n} tiles, height {total(lv)}")
}
```

**Expected compile error**

```k error
struct Level {
    hp: int
}

fun main() {
    lv := shared[Level](Level{hp: 3})
    lv.hp = 5
}
```

### Task rules

#### Return a value or send it over a channel instead of modifying a global
**Expected compile error**

```k error
seen := 0

fun work(x: int) {
    seen += x
}

fun main() {
    task work(1)
}
```
```k run
import "std:fmt"

fun work(x: int) -> int {
    return x * 10
}

fun main() {
    h := task work(4)
    fmt.println("{h.wait()}")
}
```

#### Keep the task handle and call h.wait() to collect its result
**Expected compile error**

```k error
fun work(x: int) -> int {
    return x * 10
}

fun main() {
    task work(4)
}
```
```k run
import "std:fmt"

fun work(x: int) -> int {
    return x * 10
}

fun main() {
    parts: list[task[int]]
    for k in 1..=3 {
        parts.push(task work(k))
    }
    total := 0
    for p in *parts {
        total += p.wait()
    }
    fmt.println("{total}")
}
```
