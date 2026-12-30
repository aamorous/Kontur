## Temporary memory

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#temp) · [All chapters](../../doc.md)

The compiler tracks calls to `temp.reset()` and changes to globals through direct calls, function variables, returned functions and callbacks. Creating `fun() { temp.reset() }` does not run it. When several callbacks are possible, the compiler combines their effects conservatively. Finish using a borrow before the call or take a copy with `.clone()`.

Use `temp.reserve(bytes)` to retain capacity between frames. After a reset, usage drops to zero while one block of at least 64 KiB stays available. Existing strings survive a reserve operation. Exceeding the budget may allocate more memory. Call `temp.reserve(0)` followed by `temp.reset()` to release the reserve. It is always released at the end of a thread, task or `main`. Long interpolations without function calls can use this buffer. Expressions that might reset it need a heap builder.

```k run
import "std:temp"

fun main() {
    temp.reserve(65536)
    for frame in 0..100 {
        text := "frame {frame:100}"
        assert(text.len >= 100)
        temp.reset()
        assert(temp.used() == 0)
    }
    temp.reserve(0)
    temp.reset()
}
```

Use temporary memory for strings needed during one frame. An interpolation such as `"page {cur} of {total}"` uses a bump allocation. Call `temp.reset()` to release the whole group. Use `temp.used()` to see whether usage grows from frame to frame. Each thread and task has its own temporary memory. Kontur clears it at the end of `main`, a task or a chunk of a parallel loop. A long-running game can still accumulate data if it never resets its frame storage.

```k run
import "std:fmt"
import "std:temp"

fun label(cur: int, total: int) -> string {
    return "page {cur} of {total}"
}

fun main() {
    for frame in 0..3 {
        t := label(frame + 1, 3)
        fmt.println("{t}")
        temp.reset()                     // end of frame
    }
}
```

**In a loop**, the compiler can rewind temporary memory after each iteration when none of its strings remain in use. The runtime may retain a free 64 KiB block for the next iteration. This capacity does not count toward `temp.used()`. An explicit reset releases unreserved blocks. Suspending a task releases its empty automatic cache but preserves live strings and explicit reserves.

In a numeric `for i in 0..n` loop, the compiler may reuse memory at the start of the next iteration when an outer view always receives new text before anyone reads the previous value. It preserves the final value and any strings created before the loop. When a read, `break` or final `continue` could keep an earlier value, memory stays live until reset. This optimization excludes parallel loops, container iteration and loops split across task resumptions. Reset explicitly when a frame spans several calls.

```k run
import "std:fmt"
import "std:temp"

fun main() {
    total := 0
    for i in 0..100000 {
        line := "line {i} of 100000"  // temporary storage can be reused
        total += line.len
    }
    fmt.println("{total} {temp.used()}")   // temp.used() — 0
}
```

An explicit borrow of an interpolated string depends on `temp`. The compiler rejects using it after a reset, including a reset in another function. A separate task has its own temporary memory. An ordinary variable such as `text := "value {x}"` keeps an independent string. You can also request a copy with `.clone()`.

**Expected compile error**

```k error
import "std:fmt"
import "std:temp"

fun main() {
    n := 1
    t := &"{n}"
    temp.reset()
    fmt.println("{t}")
}
```
