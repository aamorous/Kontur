## Control flow

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#control) · [All chapters](../../doc.md)

### if

```k run
import "std:fmt"

fun main() {
    hp := 15
    if hp <= 0 {
        fmt.println("game over")
    } else if hp < 20 {
        fmt.println("low: {hp}")
    } else {
        fmt.println("healthy")
    }
    kind := hp > 10 ? "alive" : "barely"     // ?: is an expression
    fmt.println("{kind}")
}
```

An `if` condition must be a `bool`. An integer in `if n { }` is an error. Use `if x := opt { }` to enter the block only when an optional has a value.

### for

Use `for` with a condition, range, list, array, map, enum, channel or iterator call.

```k run
import "std:fmt"

enum Dir {
    Up
    Down
}

fun main() {
    for i in 0..3 { // 0 1 2
        fmt.print("{i} ")
    }
    for i in 0..=3 { // 0 1 2 3
        fmt.print("{i} ")
    }
    fmt.println("")
    names: list[string] = {"fox", "wolf"}
    for n in &names {
        fmt.print("{n} ")
    }
    for i, n in &names { // index and element
        fmt.print("{i}:{n} ")
    }
    fmt.println("")
    nums: list[int] = {1, 2, 3}
    for x in *nums { // modify each element
        x *= 10
    }
    for d in &Dir {
        fmt.print("{d} ")
    }
    fmt.println("{nums[2]}")
    n := 0
    for n < 3 { // conditional loop
        n += 1
    }
    for {                                        // unbounded loop
        n += 1
        if n == 10 {
            break
        }
    }
    fmt.println("{n}")
}
```

- `for x in &nums` gives read access. A struct larger than 32 bytes, including padding, can be read through a pointer without copying. This applies to lists, arrays, maps, pools and `parallel for`. A `soa list` stores the fields separately. An iterator call returns a value on each step.
- In `for i, x in ...`, the first name is an index for a list or array, a key for a map, a byte offset for a string and the iteration count for an iterator call. In `"ёж"` the second character starts at byte 2.
- To modify an element use `for x in *items` or `for i, x in *items`.
- The access mode covers the whole collection. The index is always read by value.
- `for x in items` consumes an owned list. Each step moves the next element into `x`. Early exits via `break`, `return` or `?` release the remaining elements.
- Avoid changing the shape of a collection during iteration. A `push` could relocate its elements.

`a..=b` includes the final value and stops after it, even at the maximum of the type and even after `continue`. When `a > b`, the loop has no iterations. It evaluates the lower bound once and then the upper bound once, before entering the loop.

```k run
import "std:fmt"

fun main() {
    last: u8 = 255
    for i in last..=last {
        fmt.println(i) // exactly one iteration
        continue
    }
}
```

**Expected compile error**

```k error
fun main() {
    nums: list[int] = {1, 2}
    for x in &nums {
        nums.push(x)
    }
}
```

### Iterators

In `for x in it.next()` the loop calls the function returning `T?` **on every iteration** until it returns `none`. Each `x` is released at the end of its iteration. Write `for i, x in ...` to get the iteration number as well. The iterator needs no special interface or method name. A type can support several traversals such as `it.words()` and `it.lines()`. Keep the iterator in a variable so each call advances the same state.

```k run
import "std:fmt"

struct Count {
    at: int
    to: int
}

fun next(c: *Count) -> int? {
    if c.at >= c.to {
        return none
    }
    c.at += 1
    return c.at - 1
}

fun main() {
    five: Count = {at: 5, to: 8}
    for i, x in next(*five) {
        fmt.print("{i}:{x} ")                    // 0:5 1:6 2:7
    }
    c: Count = {at: 0, to: 10}
    for x in next(*c) {
        if x == 3 {
            break
        }
    }
    fmt.println("continue from {c.at}")  // c resumes at 4
}
```

Writing `for x in &c` here produces a diagnostic suggesting `for x in c.next()`.

The `std:strings` iterators `strings.each_line(s)`, `each_field(s)` and `each_split(s, sep)` borrow pieces of text without building a list. The loop creates a small state object such as `strings.Lines`. The corresponding `lines`, `fields` and `split` functions return lists. You cannot change `s` while iterating over borrowed slices. See [custom iterators](https://aamorous.github.io/Kontur/en.html#own-iterator) and [regex.each](https://aamorous.github.io/Kontur/en.html#std-regex). The editor indicates which calls repeat and what the index represents.

Initialize manual iterator state with `strings.empty_lines()`, `strings.empty_fields()` or `strings.empty_splits()`. The internal fields are private.

```k run
import "std:fmt"
import "std:strings"

fun main() {
    csv := "fox;3\nwolf;5\n"
    total := 0
    for line in strings.each_line(csv) {
        for i, part in strings.each_split(line, ";") {
            if i == 1 {
                total += strings.parse_int(part) or 0
            }
        }
    }
    fmt.println("{total}")                        // 8
}
```

### Loop labels

A label before a `for` loop lets you target it with `break name` or `continue name` from a nested loop. Kontur releases the inner values and runs deferred actions on the way out.

```k run
import "std:fmt"

fun main() {
    grid: list[list[int]] = {{1, 2, 3}, {4, -5, 6}, {7, 8, 9}}
    at := -1
    rows: for r in 0..grid.len {
        for c in 0..grid[r].len {
            if grid[r][c] < 0 {
                at = r * 10 + c
                break rows                    // leave both loops
            }
        }
    }
    fmt.println("negative value at {at}")
    good := 0
    lines: for row in &grid {
        for x in &row {
            if x < 0 {
                continue lines                // skip the rest of this row
            }
        }
        good += 1
    }
    fmt.println("rows without negative values: {good}")
}
```

- You can write `x or break name` and `x or continue name`.
- Only `for` loops take labels. Use distinct labels for nested loops.

**Expected compile error**

```k error
fun main() {
    for i in 0..3 {
        break rows
    }
}
```

### switch

Each branch ends automatically. List multiple cases with commas. Switch on a number, a string, a `bool`, an enum or a union.

```k run
import "std:fmt"

enum Dir {
    Up
    Down
    Left
    Right
}

fun name(d: &Dir) -> &string = switch d {
case Up, Down: "vertical"
case Left, Right: "horizontal"
}

fun main() {
    fmt.println("{name(Dir.Left)}")
    cmd := "go"
    switch cmd {
    case "start", "go":
        fmt.println("go")
    default:
        fmt.println("?")
    }
    d := Dir.Up
    part switch d {            // handle only selected cases
    case Up:
        fmt.println("up")
    }
}
```

An enum or union switch must cover every variant or include `default`. Adding a variant causes the compiler to flag switches that need attention. Use `part switch` when you deliberately want to handle a subset.

If all branches return or panic, the function needs no further `return`. A union always holds one variant. Use `Event?` and `none` for absence.

A switch can be an expression. Write `color := switch status { ... }`, `return switch status { ... }` or `fun name(...) -> &string = switch status { ... }`. Each branch has one expression after the colon. Kontur evaluates the input once, tries case expressions in order and runs only the first match.

Switch expressions are exhaustive. For enums and unions, cover all variants or supply `default`. For `bool`, cover both values or use `default`. Numbers and strings require `default`. A `part switch` is a statement only. Branches share a compatible type and inherit the expected type from the assignment, argument or return context. Normal ownership, borrowing, `.take()` and `?` rules apply. In `switch value in expression` each result or union branch can use its own payload through `value`.

Integer cases support ranges. `0..10` excludes 10 while `10..=20` includes 20. Combine ranges and individual values with commas. Empty constant ranges are an error. Overlaps select the first matching case. Strings and enums cannot use ranges.

```k run
import "std:fmt"

fun main() {
    n := 10
    switch n {
    case 0..10:
        fmt.println("less than ten")
    case 10..=20, 100:
        fmt.println("ten through twenty, or one hundred")
    default:
        fmt.println("other")
    }
}
```

```k run
import "std:fmt"

struct Circle {
    r: f32
}

struct Rect {
    w: f32
    h: f32
}

union Shape {
    Circle
    Rect
}

fun area(s: &Shape) -> f32 {
    switch v in s {
    case Circle:
        return 3 * v.r * v.r
    case Rect:
        return v.w * v.h
    }
}

fun main() {
    fmt.println("{area(Circle{r: 1})} {area(Rect{w: 2, h: 3})}")
}
```

**Expected compile error**

```k error
enum Dir {
    Up
    Down
    Left
}

fun main() {
    d := Dir.Up
    switch d {
    case Up:
    case Down:
    }
}
```

### defer

`defer` runs when control leaves its block, including via `return`, `break` or `continue`. Several actions run in reverse order. A deferred action reads values at exit and transfers ownership at that point. Until then, ordinary code can use the value. The borrow checker takes the order of deferred actions into account.

```k run
import "std:fmt"

fun work(fail: bool) {
    fmt.println("opened")
    defer fmt.println("closed")
    if fail {
        return
    }
    fmt.println("working")
}

fun main() {
    work(false)
    work(true)
}
```

`errdefer` runs only when the function returns an error through `return fail ...`, `?` or an existing failure result. Use it to undo partial work such as writing a temporary file. A successful return, ordinary scope exit or `break` skips it. Handle, propagate or explicitly discard errors within an `errdefer` with `_ =`. A pending error checked only there still needs a handler on the success path. Checks respect the reverse order of deferred actions.

```k run
import "std:fmt"

fun save(log: *list[string], success: bool) -> void or string {
    log.push("writing")
    errdefer log.push("removed partial write")  // only on error
    defer log.push("closed")                     // always
    if !success {
        return fail "disk full"
    }
    return ok
}

fun main() {
    log: list[string]
    _ = save(*log, true)
    _ = save(*log, false)
    for l in &log {
        fmt.println(l)
    }
}
```

### Control flow in practice

#### Conditions require bool. Compare a number explicitly.
**Expected compile error**

```k error
fun main() {
    lives := 3
    if lives {
    }
}
```
```k run
import "std:fmt"

fun main() {
    lives := 3
    if lives > 0 {
        fmt.println("still alive")
    }
}
```

#### Cover every enum variant or use part switch
**Expected compile error**

```k error
enum Dir {
    Up
    Down
    Left
}

fun main() {
    d := Dir.Up
    switch d {
    case Up:
    case Down:
    }
}
```
```k run
import "std:fmt"

enum Dir {
    Up
    Down
    Left
}

fun main() {
    d := Dir.Left
    switch d {
    case Up, Down:
        fmt.println("vertical")
    case Left:
        fmt.println("left")
    }
    part switch d {
    case Left:
        fmt.println("that is all we need")
    }
}
```

#### Iterate over a map with a key and a value
**Expected compile error**

```k error
fun main() {
    counts: map[string, int]
    counts["forest"] = 2
    for v in &counts {
    }
}
```
```k run
import "std:fmt"

fun main() {
    counts: map[string, int]
    counts["forest"] = 2
    counts["river"] = 1
    for k, v in &counts {
        fmt.println("{k}: {v}")
    }
}
```

#### Collect new items separately and append after the loop
**Expected compile error**

```k error
fun main() {
    nums: list[int] = {1, 2, 3}
    for x in &nums {
        nums.push(x * 10)
    }
}
```
```k run
import "std:fmt"

fun main() {
    nums: list[int] = {1, 2, 3}
    more: list[int]
    for x in &nums {
        more.push(x * 10)
    }
    for x in &more {
        nums.push(x)
    }
    fmt.println("{nums.len}")
}
```

#### Use * to modify elements in a loop
**Expected compile error**

```k error
fun main() {
    hp: list[int] = {10, 20}
    for x in &hp {
        x -= 1
    }
}
```
```k run
import "std:fmt"

fun main() {
    hp: list[int] = {10, 20}
    for x in *hp {
        x -= 1
    }
    fmt.println("{hp[0]} {hp[1]}")
}
```
