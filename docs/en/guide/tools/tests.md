## Testing

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#tests) · [All chapters](../../doc.md)

Write tests next to your code as `@test` functions. They take no arguments and return either nothing or `void or string`. Run `kontur test file.k`. Each test runs separately so a panic in one test leaves the rest free to run.

Pass multiple files or directories with `kontur test tests/regressions tests/diagnostics --plain --strict-c`. The runner checks every path and returns a nonzero code if any test fails. In a public checkout, `kontur test` with no paths runs built-in tests. An unknown flag or a missing `--seed` value is a command error.

**Requires a native build**
Save the complete test module as math.k and run kontur test math.k.

```k native requires=Save the complete test module as math.k and run kontur test math.k.
import "std:strings"

fun add(a: int, b: int) -> int {
    return a + b
}

@test fun adds() {
    assert(add(2, 3) == 5)
}

@test fun parses() -> void or string {
    n := strings.parse_int("12")?     // propagating an error fails this test
    assert(n == 12)

    return ok
}
```

```sh
$ kontur test math.k
ok math.k adds
ok math.k parses
```

A standalone test can declare expectations in trailing comments. Write `// output:` followed by comment lines with expected output, `// error: …` for an expected compile error, or `// panic: …` for a runtime panic. Use `// checked panic: …` when a panic requires runtime checks. In `--plain` mode the runner then skips `main` and runs the other `@test` functions. Use `// exit: 1` to check an ordinary exit with status 1. See [diagnostic tests](https://github.com/aamorous/Kontur/tree/main/tests/diagnostics). Russian markers are also supported. By default `kontur test` uses ASan and UBSan. Leak checks are enabled on Linux and disabled by default on macOS for Apple Clang compatibility. You can set `ASAN_OPTIONS` yourself or pass `--plain` to disable sanitizers.

**Reproducible task scheduling.** Normally tasks run on several worker threads in an order that can vary between runs. With `kontur test --seed 7` or `KONTUR_SEED=7 ./program`, the scheduler runs tasks one at a time on the main thread while it waits. The seed selects which ready task runs next. Repeat a failing test with the same seed or try a range of seeds to explore other schedules. Put `// seed: 7` in the test to keep a particular seed. This does not control OS threads started with `thread f(x)`, network timing or timers.

**Check only**
Save to a file and run kontur test file.k. The seed comment fixes the scheduling order.

```k check native id=seeded-tasks requires=Save to a file and run kontur test file.k. The seed comment fixes the scheduling order.
import "std:fmt"

fun worker(id: int, out: &chan[int]) {
    for i in 0..3 {
        out.send(id * 10 + i)
    }
}

fun main() {
    out := chan[int](100)
    for id in 1..5 {
        task worker(id, out.clone())
    }
    for i in 0..12 {
        if i > 0 {
            fmt.print(" ")
        }
        fmt.print(out.recv() or -1)
    }
    fmt.println("")
}
// seed: 2
// output:
// 40 10 11 12 20 21 22 30 31 32 41 42
```

**Checking generated C.** AddressSanitizer and UBSan help detect invalid memory accesses, double frees and undefined behavior. Use `kontur test --tsan` for a separate ThreadSanitizer run to look for races in `unsafe`, native code and the runtime. `kontur test --strict-c` compiles generated C with `-Wall -Wextra -Werror`. Report warnings in generated code to the compiler project. Run `kontur test --plain` to exercise optimized release paths such as the task allocator without sanitizer instrumentation. Compiler contributors can use `kontur self same-c` to compare generated output across bootstrap builds. `kontur self check-c` uses GCC's static analyzer and MemorySanitizer to check generated C.
