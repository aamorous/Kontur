## Handling success and failure

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#errors) · [All chapters](../../doc.md)

A result `T or E` stores one of two variants. The success variant `ok value` holds a `T` and `fail error` holds an `E`. Errors can be ordinary strings, structs or unions. Only one variant is active, so you never need a dummy return value, a special `err` constructor or a successful `nil`.

```k run
import "std:fmt"
import "std:strings"

fun parse_age(s: &string) -> int or string {
    if s.len == 0 {
        return fail "missing age"
    }
    n := strings.parse_int(s)?
    if n < 0 {
        return fail "age {n} is negative"
    }
    return ok n
}

fun main() {
    inputs: list[string] = {"42", "", "fox", "-3"}
    for s in &inputs {
        switch value in parse_age(s) {
        case ok:
            fmt.println("age {value}")
        case fail:
            fmt.println("error: {value}")
        }
    }
}
```

Handle a result, pass it on or discard it explicitly with `_ =`. The binding `value` in the switch header has type `int` in the success branch and `string` in the failure branch. Its scope ends with the branch. A switch must handle both cases. You can save a result and inspect it later. Renaming or cloning it leaves the responsibility to handle it in place. This applies to `T or E` itself. An ordinary value of type `E` has no such obligation.

**Expected compile error**

```k error
fun load() -> int or string {
    return fail "file not found"
}

fun main() {
    pending := load()
}
```

**Expected compile error**

```k error
fun load() -> int or string {
    return ok 7
}

fun main() {
    switch value in load() {
    case ok:
        assert(value == 7)
    }
}
```

The constructor needs the complete result type. In `return ok 7` the function signature provides it. In a variable declaration, give the type on the left. Here `fail "busy"` constructs a value for another function to handle.

```k run
import "std:fmt"

fun show(pending: int or string) {
    switch value in pending {
    case ok:
        fmt.println("Accepted {value}")
    case fail:
        fmt.println("Rejected: {value}")
    }
}

fun main() {
    pending: int or string = fail "busy"
    fmt.println("The result can be handled later")
    show(pending)
    show(ok 7)
}
```

With `pending := ok 7` alone the compiler cannot infer the error type. The constructors `ok` and `fail` are contextual built-ins. Ordinary variables and functions with the same names can shadow them.

### Typed errors

Choose an enum when the caller needs to distinguish failure reasons. The function returns one with `return fail`. Inside `case fail` the caller receives the enum, so a nested switch can check all variants.

```k run
import "std:fmt"

struct Slot {
    number: int
}

enum SlotError {
    InvalidNumber
    Busy
}

fun reserve(number: int, busy: bool) -> Slot or SlotError {
    if number < 1 {
        return fail SlotError.InvalidNumber
    }
    if busy {
        return fail SlotError.Busy
    }
    return ok Slot{number: number}
}

fun show(number: int, busy: bool) {
    switch value in reserve(number, busy) {
    case ok:
        fmt.println("Reserved seat {value.number}")
    case fail:
        switch value {
        case InvalidNumber:
            fmt.println("Seat numbers start at 1")
        case Busy:
            fmt.println("Seat already taken")
        }
    }
}

fun main() {
    show(5, false)
    show(5, true)
    show(0, false)
}
```

### Success without data

For `void or E`, use `return ok`. Check such a call with `?` on its own line. Failure exits the current function immediately. Success continues at the next statement.

```k run
import "std:fmt"

fun check_access(allowed: bool) -> void or string {
    if !allowed {
        return fail "access denied"
    }
    return ok
}

fun load(allowed: bool) -> int or string {
    check_access(allowed)?
    return ok 42
}

fun main() {
    assert((load(true) or -1) == 42)
    assert((load(false) or -1) == -1)
    switch value in load(false) {
    case ok:
        assert(false)
    case fail:
        fmt.println(value)
    }
}
```

### Expression bodies and fallbacks

The body after `=` returns the whole result. In this example division only occurs for a nonzero divisor. The caller can choose a fallback number.

```k run
fun divide(a, b: int) -> int or string = b == 0 ? fail "division by zero" : ok (a / b)

fun main() {
    assert((divide(8, 2) or -1) == 4)
    assert((divide(8, 0) or -1) == -1)
}
```

### Missing values and failed lookups

The type `User? or string` distinguishes three outcomes. A lookup can find a user, finish successfully with no match or fail. The second function requires a match and turns `none` into its own error.

```k run
struct User {
    id: int
}

fun lookup(id: int) -> User? or string {
    if id < 1 {
        return fail "id must be positive"
    }
    if id != 7 {
        return ok none
    }
    return ok User{id: id}
}

fun require_user(id: int) -> User or string {
    maybe := lookup(id)?
    user := maybe or return fail "user not found"
    return ok user
}

fun main() {
    assert((require_user(7) or User{}).id == 7)
    switch value in require_user(8) {
    case ok:
        assert(false)
    case fail:
        assert(value == "user not found")
    }
    switch value in require_user(0) {
    case ok:
        assert(false)
    case fail:
        assert(value == "id must be positive")
    }
}
```

In a type, `or` associates to the right, so `A or B or C` means `A or (B or C)`. An optional binds first. Thus `User? or string` has an optional success value while `(User or string)?` makes the whole result optional. In `string or string` the tags `ok` and `fail` still distinguish the two cases. Normal copy and move rules apply. Only the active payload is destroyed or cloned. Built-in `.clone()` requires both types to support cloning, even when the active variant contains no resources.

Ordinary function results must also be used. A function declared `@discardable`, some container operations and C functions allow calls without `_ =`.

**Expected compile error**

```k error
fun twice(x: int) -> int {
    return x * 2
}

fun main() {
    twice(3)
}
```

### Propagating errors with ? and handling them with or

With `value := operation()?` the caller extracts a success or returns the error. Its own signature must return `U or E` with a compatible error type. Its success type `U` may differ. For `void or E` use `return ok` or `return fail error`. A failed `main() -> void or string` prints the message and exits with code 1.

On an expression, `?` is an operator. The type of `operation()` is `T or E` and the type of `operation()?` is `T`. The enclosing function still returns `U or E`. The operator adds no additional wrapper. Failure exits the current function, while success continues after the call.

Attach the suffix directly as in `operation()?`. In the conditional expression `ready ? yes : no` a space precedes the question mark. Optional access such as `hero?.name` reads a field without returning early. To propagate a failure before accessing the field, use parentheses.

`(find_hero()?).name`.

```k run
import "std:fmt"
import "std:strings"

fun sum_all(words: &list[string]) -> int or string {
    total := 0
    for w in &words {
        n := strings.parse_int(w)?
        total += n
    }
    return ok total
}

fun main() -> void or string {
    good: list[string] = {"1", "2", "3"}
    total := sum_all(&good)?
    fmt.println("sum {total}")
    return ok
}
```

To add context, inspect the failure and construct a new error explicitly.

```k run
import "std:fmt"
import "std:strings"

fun age(s: &string) -> int or string {
    switch result_value in strings.parse_int(s) {
    case ok:
        n := result_value
        return ok n
    case fail:
        reason := result_value
        return fail "age {s}: {reason}"
    }
}

fun main() {
    switch result_value_1 in age("forty") {
    case ok:
        value := result_value_1
        fmt.println(value)
    case fail:
        reason := result_value_1
        fmt.println(reason)
    }
}
```

Both `T?` and `T or E` let you propagate a missing value or failure with `?`, or choose an action with `or`.

| Expression | If the value is missing or the operation fails |
|---|---|
| `value := f()?` | Forward the failure, or return `none` for an optional. |
| `value := f() or return ok 0` | Return a successful result of your own. |
| `value := f() or 1` | Use a fallback value. |
| `value := f() or break` | Exit the loop. |
| `value := f() or continue` | Start the next iteration. |

Use `or return value` to choose your own return value and `?` to forward the original error. A bare `or return` is no longer supported.

The right side of `or` runs only on failure. You can nest it in a condition, an argument or a conditional expression. A skipped branch of `&&`, `||` or `?:` never evaluates its fallback.

```k run
calls: int

fun fallback() -> int {
    calls += 1
    return 3
}

fun main() {
    a: int? = none
    b: int? = none
    assert((a or (b or 3)) == 3)
    assert(!(false && (a or fallback()) > 0))
    assert(calls == 0)
    assert((a or fallback()) == 3 && calls == 1)
}
```

Use `T?` for a normal absence without a reason, such as `find`, `map.get` or `pop`. Use `T or E` for failure with a reason. With `User? or string` you can distinguish a matching user, `ok none` and `fail message`.

### Structs and unions as errors

The type on the right of `or` can be a struct or union. The success case already has its own tag, `ok`. Use an ordinary `switch value in error` inside `case fail` to distinguish error variants.

```k run
import "std:fmt"

struct Empty {}

struct Not_Digit {
    at: int
}

union Parse_Error {
    Empty
    Not_Digit
}

fun parse(s: &string) -> int or Parse_Error {
    if s.len == 0 {
        return fail Empty{}
    }
    n := 0
    for i in 0..s.len {
        c := s[i]
        if c < '0' || c > '9' {
            return fail Not_Digit{at: i}
        }
        n = n * 10 + int(c - '0')
    }
    return ok n
}

fun main() {
    words: list[string] = {"123", "", "12x"}
    for w in &words {
        switch result_value in parse(w) {
        case ok:
            n := result_value
            fmt.println("= {n}")
        case fail:
            reason := result_value
            switch detail in reason {
            case Empty:
                fmt.println("empty")
            case Not_Digit:
                fmt.println("expected a digit at {detail.at}")
            }
        }
    }
}
```

### Optional values

A `T?` contains a value or `none`. Use `if x := opt { }` for a present value, `opt or 0` for a fallback or `opt?` for propagation. The result of `opt?` is a `T`. An absent value returns `none` from a function with an optional result or exits a `void` function. Other function results cannot return `none`.

```k run
fun next_at(values: &list[int], index: int) -> int? {
    n := values.get(index)?
    return n + 1
}

fun main() {
    values: list[int] = {10, 20}
    assert((next_at(&values, 0) or -1) == 11)
    assert((next_at(&values, 5) or -1) == -1)
}
```

```k run
import "std:fmt"

fun find(names: &list[string], who: &string) -> int? {
    for i, n in &names {
        if n == who {
            return i
        }
    }
    return none
}

fun main() {
    names: list[string] = {"fox", "wolf", "hedgehog"}
    if i := find(&names, "wolf") {
        fmt.println("wolf at index {i}")
    }
    j := find(&names, "cat") or -1
    fmt.println("{j}")
    for {
        last := names.pop() or break
        fmt.print("{last} ")
    }
    fmt.println("")
}
```

A field access such as `x?.f` yields `none` when the optional is empty. Chain lookups as in `hero?.weapon?.name`. Optional fields stay at a single optional layer. The chain reads without moving and finishes with a copyable value or borrowed string. Use `.clone()` for an independent string and `or` for a fallback.

```k run
import "std:fmt"

struct Weapon {
    name: string
    dmg: int
}

struct Hero {
    name: string
    weapon: Weapon?
}

fun main() {
    a: Hero? = Hero{name: "Ilya", weapon: Weapon{name: "mace", dmg: 7}}
    b: Hero? = Hero{name: "Alex"}
    c: Hero?
    fmt.println(a?.weapon?.name or "unarmed")
    fmt.println(b?.weapon?.name or "unarmed")
    fmt.println("{c?.name or "nobody"}, damage {a?.weapon?.dmg or 0}")
}
```

- To read a nested container, use `if h := &heroes.get(key) { ... h.items ... }`.

**Expected compile error**

```k error
struct Bag {
    items: list[string]
}

fun main() {
    b: Bag?
    n := b?.items
}
```

### Safe lookup with get

Indexing with `hp[i]`, `prices["bow"]` or `enemies[h]` assumes the element exists. A missing element causes a panic. Use `get` to receive a `T?` and decide how to handle absence. Lists, maps and pools share this pattern.

| Container | Must exist | Might be absent | Read in place | Modify in place |
|---|---|---|---|---|
| list | `xs[i]` | `xs.get(i) or 0` | `if v := &xs.get(i)` | `if v := *xs.get(i)` |
| map | `m[k]` | `m.get(k) or 0` | `if v := &m.get(k)` | `if v := *m.get(k)` |
| pool | `p[h]` | `p.get(h) or ...` | `if v := &p.get(h)` | `if v := *p.get(h)` |

- `x := m.get(k) or 0` chooses a fallback. You can read a string view with `name := m.get(k) or "none"` or a field with `m.get(k)?.hp or 0`. Use `m[k].clone()` to copy an entire owned value and `m.remove(k)` to extract it.

- `if v := m.get(k) { ... }` enters only if the element exists. The value is copyable or a borrowed string.
- `if v := &m.get(k) { ... }` explicitly borrows an element, including a nested container.
- `if v := *m.get(k) { ... }` gives mutable access to the element in the container.
- `x := m.get(k)?` propagates absence. Inside a loop, `or break` and `or continue` are alternatives.
- To check membership, use `m.has(k)` or `pool.has(h)`. For lists check `0 <= i && i < xs.len`.

While using a borrowed element, avoid insertions or removals that could relocate it. A mutable borrow can change the element itself. A borrow starts when a view is assigned and ends when replaced or no longer used. The compiler tracks branches, exits and repeated iterations. Merely declaring an empty view does not block the container. A pool allows one exception for removing the current element during traversal.

```k run
import "std:fmt"

fun main() {
    names: list[string]
    keep: string
    names.push("x")
    keep = (names[0]).clone()
    fmt.println(keep)
    names.push("y")
    keep = (names[1]).clone()
    fmt.println(keep)
}
```

Map indexing `m[k]` requires an existing entry. Use `m.get(k)` for a copyable value or borrowed string, `if v := &m.get(k)` to borrow explicitly or `m.remove(k)` to take ownership and delete the key.

`remove(k)` returns `V?`. An existing entry may hold zero, `false` or an empty string. Each counts as a present value. A standalone call removes and releases the element. A pool's `p.remove(h)` returns `T?` and invalidates the old handle.

Calling `take()` on a container moves the whole container and leaves an empty one. Calling `m[k].take()` on an existing key leaves the key in place with an initial value the current package must be allowed to construct. Use `m[k].take(replacement)` to provide a replacement. Calls to `m.take(k)` and `p.take(h)` have been replaced by `remove`.

```k run
import "std:fmt"

fun main() {
    m: map[string, list[int]]
    m["a"].push(7)
    mine := m.remove("a")?
    fmt.println("{mine[0]} {m.has("a")}")
    m["b"].push(8)
    value := m["b"].take()
    fmt.println("{value[0]} {m.has("b")} {m["b"].len}")
    all := m.take()
    fmt.println("{all.len} {m.len}")
}
```

Maps append new entries. A removal fills the gap with the last entry, so iteration order can change. Store keys in a separate list for a stable order.

```k run
import "std:fmt"

struct Hero {
    name: string
    hp: int
}

fun main() {
    heroes: map[string, Hero]
    heroes["ilya"] = {name: "Ilya", hp: 30}
    heroes["alex"] = {name: "Alex", hp: 20}
    fmt.println(heroes["ilya"].name)                 // panics if the key is absent
    hp := heroes.get("wizard")?.hp or 0               // use 0 for a missing key
    name := (heroes.get("alex")?.name or "nobody").clone()     // copy the string at the end of the chain
    gone := heroes.remove("ilya") or Hero{}            // take ownership of the removed item
    fmt.println("{hp} {name} {gone.hp} {heroes.len}")
}
```

Other optional results include `pop()` on a list, `os.env(name)` and `ch.try_recv()`. Use `h.ready()` for a boolean readiness check without taking a task result. Prefer `get` when a key or handle comes from a file, network request or user input.

```k run
import "std:fmt"
import "std:os"

struct Enemy {
    name: string
    hp: int
}

fun main() {
    // map from item name to price
    prices: map[string, int]
    prices["sword"] = 120
    prices["shield"] = 80
    sword := prices.get("sword") or 0          // present, so the price is 120
    bow := prices.get("bow") or 0            // absent, so use 0
    fmt.println("sword {sword}, bow {bow}")

    if p := prices.get("shield") {               // p is available inside the branch
        fmt.println("shield costs {p}")
    } else {
        fmt.println("no shield")
    }

    if !prices.has("bow") {
        fmt.println("bow is out of stock")
    }

    // Removing an enemy invalidates its handle.
    enemies: pool[Enemy]
    orc := enemies.add(Enemy{name: "orc", hp: 30})
    bat := enemies.add(Enemy{name: "bat", hp: 5})
    enemies.remove(bat)
    if e := *enemies.get(orc) {               // modify the enemy in place
        e.hp -= 10
    }
    if e := *enemies.get(orc) {
        fmt.println("{e.name}: {e.hp}")
    }
    if enemies.has(bat) {
        fmt.println("bat is alive")
    } else {
        fmt.println("bat is gone")
    }

    // Other optional results
    stack: list[int] = {1, 2}
    top := stack.pop() or -1                  // empty stack, use -1
    home := os.env("HOME") or "/"             // missing variable, use the root directory
    fmt.println("{top} {home.len > 0}")
}
```

Lists use an index and maps use a key. Both support borrowing and updating strings or nested lists without copying.

```k run
import "std:fmt"

fun main() {
    hp: list[int] = {30, 10, 20}
    i := 7
    fmt.println("{hp.get(1) or 0} {hp.get(i) or -1}")   // index 7 is absent
    if x := *hp.get(0) {
        x -= 5                                     // the element itself
    }

    names: list[string] = {"fox", "wolf"}
    if n := &names.get(1) {                    // borrow without copying
        fmt.println("{n}: {n.len} bytes")
    }

    stock: map[string, list[int]]
    stock["bow"] = {1, 2}
    if s := *stock.get("bow") {                    // mutate a list inside a map
        s.push(3)
    }
    if s := &stock.get("sword") {
        fmt.println("unreachable: {s.len}")
    } else {
        fmt.println("no swords")
    }
    fmt.println("{hp[0]} {stock["bow"].len}")
}
```

### Errors and optionals in practice

#### Handle errors or discard a result explicitly with _
**Expected compile error**

```k error
fun save(path: &string) -> void or string {
    return ok
}

fun main() {
    save("game.sav")
}
```
```k run
import "std:fmt"

fun save(path: &string) -> void or string {
    return ok
}

fun main() {
    switch e in save("game.sav") {
    case fail:

        fmt.println("save failed: {e}")
        _ = save("backup.sav")
        fmt.println("done")

    case ok:
        _ = save("backup.sav")
        fmt.println("done")
    }
}
```

#### Unwrap an optional with or or a conditional binding
**Expected compile error**

```k error
fun main() {
    prices: map[string, int]
    p := prices.get("bow")
    total := p + 1
}
```
```k run
import "std:fmt"

fun main() {
    prices: map[string, int]
    prices["bow"] = 40
    p := prices.get("bow") or 0
    if q := prices.get("bow") {
        fmt.println("found: {q}")
    }
    fmt.println("{p + 1}")
}
```

#### Propagate an error with ? to a compatible result type
**Expected compile error**

```k error
import "std:strings"

fun main() {
    n := strings.parse_int("12")?
}
```
```k run
import "std:fmt"
import "std:strings"

fun double(s: &string) -> int or string {
    n := strings.parse_int(s)?
    return ok n * 2
}

fun main() {
    switch result_value in double("21") {
    case fail:
        e := result_value

    case ok:
        v := result_value

        fmt.println("{v}")
    }
}
```
