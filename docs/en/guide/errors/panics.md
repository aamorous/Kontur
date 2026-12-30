## Panics

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#panics) · [All chapters](../../doc.md)

A panic signals a programming error. Examples include an out-of-bounds access, division by zero, `panic("...")` and a failed `assert(condition)`. The program stops, reports the problem and its location, and preserves earlier output.

**Expected runtime panic**

```k panic
import "std:fmt"

fun main() {
    fmt.println("before")
    hp := 0
    assert(hp > 0)
}
```

A panic **in a task** also terminates the entire process with exit code 2. This applies to `group`, `thread` and code inside `lock`. Panics never become `fail` results automatically. Return a result explicitly when bad data is an expected outcome and the caller can recover.

```k run
import "std:fmt"

fun load(name: string) -> int or string {
    if name == "broken" {
        return fail "corrupt data"
    }
    return ok 7
}

fun main() {
    good := task load("valid")
    bad := task load("broken")
    switch result_value in good.wait() {
    case ok:
        value := result_value
        assert(value == 7)
        fmt.println("success: {value}")
    case fail:
        reason := result_value
        panic(reason)
    }
    switch result_value_1 in bad.wait() {
    case ok:
        value := result_value_1
        panic("expected an error")
    case fail:
        reason := result_value_1
        fmt.println("error: {reason}")
    }
}
```

A panic skips stack unwinding. You cannot rely on `defer`, `@drop`, global cleanup or the release of a mutex.

The process calls **`on_panic`** at most once before exiting. Use it for brief diagnostics. A mutex might be locked and other tasks might still be running. A panic in the handler does not call it again.

**Expected runtime panic**

```k panic
import "std:fmt"

fun on_panic(message: &string) {
    fmt.println("report: {message}")
}

fun main() {
    hp: int[3]
    i := 4
    fmt.println("{hp[i]}")
}
```

In debug and development builds, Linux resolves stack frames with `addr2line`. Android prints the module name and offset. Run `llvm-addr2line -f -e libmain.so` from the NDK on your development machine with the unstripped library from the same build. This works for debug shared libraries from API 24 onward, without running a separate process on the phone or adding work to each frame.

See the [panic reference](https://aamorous.github.io/Kontur/en.html#panic-ref) for a complete list.
