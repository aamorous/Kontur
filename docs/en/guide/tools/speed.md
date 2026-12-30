## Performance

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#speed) · [All chapters](../../doc.md)

Performance depends on how the program uses data, which optimizations apply to MIR and the code Clang generates. Measure the expensive part first, inspect its generated code, then repeat the measurement on your target machine.

### Finding expensive work

Save this example as `main.k`. It sums results for even elements and prints the length of a label.

```k run id=profile-example
import "std:fmt"

fun score(xs: &list[int]) -> int {
    return xs
        .where(n -> (n & 1) == 0)
        .map(n -> n * 3)
        .sum(n -> n + 1)
}

fun main() {
    xs: list[int]
    for i in 0..5000 {
        xs.push(i)
    }
    label := "score"
    count := label.clone().len
    total := score(&xs)
    fmt.println("{count} {total}")
}
```

```sh
kontur analyze main.k
kontur analyze main.k --all
kontur profile main.k
kontur build main.k --opt-report
```

**Inspect the source.** The `analyze` command reads types, storage decisions and optimized MIR without running your program. By default it covers files in the program directory and its subdirectories. Add `--all` to include imported packages. Follow the reported file, line and column to the relevant expression.

| Label | What to look for |
| --- | --- |
| `[copy]` | Replace `label.clone().len` with `label.len` here. Keep a copy when you need to transfer ownership. |
| `[capacity]` | The bounds may already determine the number of appends. Inspect the generated code before reserving space manually. |
| `[growth]` and `[allocation]` | A buffer might grow or a new owned value may be created. Measure actual allocations. |
| `[bounds]` | The initial MIR could not prove the index was in bounds. The summary also counts checks eliminated later. |
| `[vector]` | An operation such as output or an early exit can prevent the compiler from running iterations together. |

`specialized` counts small computations simplified using a known argument. For a function that selects addition or multiplication based on a flag, passing a literal `true` can leave just one operation. Arguments still evaluate in the original order.

`SIMD candidates` counts suitable loops in scalar MIR. `kontur ir main.k --asm` displays intermediate instructions. Inspect real machine instructions by building for the target architecture and running a disassembler such as `llvm-objdump -d ./app`. Measure speed separately.

**Measure a running program.** `profile` builds and executes an instrumented native binary on your computer. Use it with trusted code. Pass arguments after `--`, as in `kontur profile main.k -- data.txt`. Program output goes to stdout. The report goes to stderr. The command preserves the program's exit code.

- `wall` is elapsed time. `CPU` adds time across threads, so it can exceed elapsed time.
- `peak RSS` is the process's peak resident memory. `k_alloc` and `k_realloc` count successful calls to those functions. `requested` adds up all requested sizes, including repeated requests. Use RSS for the peak. Third-party `malloc` calls are outside these counters.
- The report lists up to 20 functions, ranked by total time including nested calls and waits. Adding the rows would count some work twice. In step-based tasks, `[step]` counts each entry into the handler, including a resume. Time suspended between steps is excluded.

Ordinary `run` and `build` omit these counters. Reading clocks and updating counters costs time, so measure final performance in a normal release build. Functions marked `#verify` receive no profiling calls. For graphics, use the [frame panel](https://aamorous.github.io/Kontur/en.html#mobile-scene).

### Automatic optimizations

The chain in `score` can become one pass without intermediate lists. Filtering happens before multiplication. The compiler must prove this transformation preserves the order of observable actions. External writes, captures and possible failures can keep the original stages separate.

For a local list filled over a known range and only read afterward, the compiler can choose denser storage. With nonnegative `i`, `i % 2` fits in one bit, `i % 256` in one byte and `i % 65536` in two. Reading still gives an `int`. With an arbitrary argument `n`, `n % 256` could be negative. The general layout of `int` in structures and the C interface stays the same.

### When two loops can run in one pass

The first loop in `transform` updates every list element. The second visits the same indexes and sums values after XOR, starting from `salt`.

```k run id=loop-fusion
import "std:fmt"

fun transform(xs: *list[int], salt: int) -> int {
    for i in 0..xs.len {
        xs[i] = (xs[i] * 3 + salt) ^ i
    }
    total := salt
    for i in 0..xs.len {
        total += xs[i] ^ i
    }
    return total
}

fun main() {
    xs: list[int] = {1, 2, 3}
    total := transform(*xs, 4)
    fmt.println("{total}")
}
```

The result is 34. In speed-optimized builds on supported processors, the compiler can feed two updated values directly into the sum without reading them back from the list. It handles an odd final element separately.

Reversing the second loop or inserting a write to the list between the loops prevents fusion. When overflow checks are enabled, they keep their order. This optimization requires no extra runtime analysis pass over the data.

Save the example as `main.k`. MIR still shows the original loops. The C emitter can combine them into one vector pass with two short tails. On such a small example Clang may compute the answer at compile time.

```sh
kontur ir main.k --pretty --optimized --function transform
kontur c main.k --ir --raw
kontur build main.k --release -o ./app
llvm-objdump -d ./app
```

### Checking vectorization

Use `kontur build main.k --opt-report` or `kontur run main.k --opt-report` to see which loops Clang vectorized and why it skipped others. The build saves generated C, bypasses the object cache and prints remarks from all translation units. `#line` preserves `.k` line numbers, though column numbers can refer to generated C. Look for an explicit success remark. Silence alone proves nothing about vectorization.

- **Bounds checks** can disappear when the compiler proves that an index is in range. This helps the C compiler vectorize loops with SSE, AVX, NEON or SIMD128 on the web. The examples below assume the list length and index remain unchanged at the access site. Mutations such as `nums.push`, `*nums` or `i += 1` may invalidate that proof.
- Release builds use **`-O3`**. Select `--cpu native` for local CPU features. For profile-guided optimization with `--pgo`, use a representative workload.
- **Arenas and `temp`** allocate by advancing a pointer and release a whole region at once.
- **Channels** store buffered values in a ring. Senders and receivers advance separate counters. See the [task benchmarks and raw measurements](https://github.com/aamorous/Kontur/tree/main/benchmarks/tasks) for comparisons with Go, Java, Elixir and Gleam.

```k run
import "std:fmt"

fun scale(nums: *list[f32], k: f32) {
    for i in 0..nums.len {
        nums[i] = nums[i] * k + 1.0       // inspect vectorization with --opt-report
    }
}

fun rises(nums: &list[int]) -> int {
    n := 0
    for i in 1..nums.len {
        if nums[i] > nums[i - 1] { // neighbors are safe because i - 1 >= 0 and i < nums.len
            n += 1
        }
    }
    return n
}

fun at(nums: &list[int], i: int) -> int {
    if i < 0 || i >= nums.len {
        return -1
    }
    return nums[i]                      // the early return excludes invalid indexes
}

fun skip_zeros(nums: &list[int], from: int) -> int {
    if from < 0 {
        return 0
    }
    i := from
    for i < nums.len && nums[i] == 0 { // i changes, so the check remains
        i += 1
    }
    return i
}

fun main() {
    nums: list[f32] = {1, 2, 3}
    scale(*nums, 2)
    ns: list[int] = {0, 0, 3, 1, 4}
    fmt.println("{nums[2]} {rises(&ns)} {at(&ns, 4)} {at(&ns, 9)} {skip_zeros(&ns, 0)}")
}
```

| Context | Access eligible for check elimination |
|---|---|
| `for i in 0..nums.len` | `nums[i]` |
| `for i in 1..nums.len - 1` | `nums[i - 1]`, `nums[i]`, `nums[i + 1]` |
| `for i, x in &nums` | `nums[i]` and also `nums[i + 1]` under `if i + 1 < nums.len` |
| `for i in 0..4`, `a: int[8] = {}` | `a[i]` … `a[i + 4]` |
| `if i >= 0 && i < nums.len { }` | `nums[i]` inside the branch |
| `if i < 0 \|\| i >= nums.len { return }` | `nums[i]` after the guard |
| `i < nums.len && nums[i] > 0` | `nums[i]` on the right of `&&` |
| `if nums.len > 0 { }` | `nums[0]` inside the branch |

`if i < nums.len` alone leaves the check in place because `i` could be negative.
