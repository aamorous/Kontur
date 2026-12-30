## Functions

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#procs) · [All chapters](../../doc.md)

Declare a function with `fun name(parameters) -> result`. Separate multiple results with commas.

```k run
import "std:fmt"

fun div_mod(a: int, b: int) -> int, int {
    return a / b, a % b
}

fun hello(name: &string, times: int = 1) {
    for _ in 0..times {
        fmt.print("Hello, {name}! ")
    }
    fmt.println("")
}

fun main() {
    q, r := div_mod(17, 5)
    fmt.println("17 = 5 * {q} + {r}")
    hello("Fox")
    hello("Wolf", times: 2)               // named argument
}
```

### Checking a result at build time

```kontur
#verify
    out: result <= a && result <= b
    out: result == a || result == b
fun minimum(a, b: int) -> int = a < b ? a : b
```

For a marked function, a native release build checks the result against the source, optimized MIR and instructions in the executable. Use `in:` clauses to restrict inputs. See the [verification guide](https://aamorous.github.io/Kontur/en/toolchain/VERIFY.html) for supported operations, requirements and the standalone command.

### Explicit returns and expression bodies

Inside braces, write `return` to return a value, including on the final line. If the whole body is one expression, put it after `=`. The signature declares the result type. A function without a result can use a call returning `void` after `=`.

```k run
import "std:fmt"

struct Point {
    x, y: int
}

fun point(x, y: int) -> Point {
    return Point{x: x, y: y}
}

fun twice(x: int) -> int = x * 2

fun checked(x: int) -> int or string {
    if x < 0 {
        return fail "negative number"
    }
    return ok twice(x)
}

fun forward(x: int) -> int or string = checked(x)

fun main() {
    p := point(3, 5)
    assert(p.x == 3 && p.y == 5)
    assert(twice(4) == 8)
    fmt.println("point ({p.x}, {p.y})")

    inputs: int[2] = {3, -1}
    for x in &inputs {
        switch value in forward(x) {
        case ok:
            assert(value == 6)
            fmt.println("success: {value}")
        case fail:
            assert(value == "negative number")
            fmt.println("error: {value}")
        }
    }
}
```

In a factory, naming the struct next to its fields shows which value you create. When the type is known on the left, use `p: Point = {x: 1, y: 2}`. Braces at statement level open a block. In an expression after `return` or `=`, they can form a literal of the expected type.

A function returning `int or string` can forward an existing result with `return checked(x)`. Return a successful number with `return ok x`. Add `?` to another call to propagate its original error. See [error handling](https://aamorous.github.io/Kontur/en.html#errors).

Every path must produce a result. Here `x <= 0` reaches the closing brace with no result.

**Expected compile error**

```k error
fun sign(x: int) -> int {
    if x > 0 {
        return 1
    }
}

fun main() {
    _ = sign(1)
}
```

Use `kontur migrate-returns path` to update an old file or directory. Use `--check` to list affected files. Repeat the command with the appropriate `--os`, `--arch` and `-D` settings for different `when` branches.

### Parameters

| Declaration | Meaning | Call |
|---|---|---|
| `x: T` | Copy a copyable value or transfer ownership | `f(x)` |
| `x: *T` | Mutate in place | `f(*x)` |
| `x: &T` | Borrow for reading | `f(&x)` |
| `nums: ..T` | Accept any number of arguments in the final parameter | `f(1, 2, 3)`, `f(..list)` |
| `a, b: T` | Give multiple parameters the same type | `f(a, b)` |
| `x: int = 5` | Supply a default value | `f()` or `f(x: 7)` |

Use `&` to read a named owner. An existing borrow, a temporary expression or a copyable value can go directly to a read parameter. A method receives its object automatically.
Local variables follow the same convention. Use `a := &items` to read, `b := *items` to mutate and `c := items` to take ownership of a list. Write `items.clone()` for an independent copy.

```k run
import "std:fmt"

struct Bag {
    items: list[string]
}

fun count(b: &Bag) -> int {                  // read
    return b.items.len
}

fun add(b: *Bag, x: &string) {               // mutate
    b.items.push((x).clone())
}

fun keep(values: list[int]) -> int {        // take ownership
    return values.len
}

fun sum(values: ..int) -> int {
    t := 0
    for x in &values {
        t += x
    }
    return t
}

fun main() {
    b: Bag
    add(*b, "sword")
    add(*b, "shield")
    nums: list[int] = {4, 5, 6}
    fmt.println("{count(&b)} {keep(nums)} {sum(1, 2, 3)} {sum()}")
    more: list[int] = {10, 20}
    fmt.println("{sum(..more)}")
}
```

The compiler points out a missing `*`.

**Expected compile error**

```k error
fun clear_all(nums: *list[int]) {
    nums.clear()
}

fun main() {
    nums: list[int] = {1}
    clear_all(nums)
}
```

A read-only parameter cannot be modified.

**Expected compile error**

```k error
struct Box {
    items: list[int]
}

fun fill(b: &Box) {
    b.items.push(1)
}

fun main() {
    b: Box
    fill(&b)
}
```

### Dot calls and overloading

You can call an ordinary function by name or through uniform function call syntax (UFCS). In `r.area()`, `r` becomes the first argument. With a mutable parameter, `r.grow(2)` means `grow(*r, 2)`. The compiler checks write access and overlapping arguments in both forms. The first parameter type can distinguish functions with the same name.

```k run
import "std:fmt"

struct Rect {
    w, h: f64
}

struct Circle {
    r: f64
}

fun area(r: &Rect) -> f64 {
    return r.w * r.h
}

fun area(c: &Circle) -> f64 {
    return 3.14159 * c.r * c.r
}

fun grow(r: *Rect, k: f64) {
    r.w *= k
    r.h *= k
}

fun main() {
    r := Rect{w: 2, h: 3}
    r.grow(2)
    c := Circle{r: 1}
    fmt.println("{r.area()} {area(c):.2}")
}
```

### Lambdas and lists

In `p -> p >= 10`, the name on the left denotes one element and the expression on the right tests it. Try another name such as `points`. The compiler gets the parameter type from the list, so `p` is an `int` for a list of integers.

```k run id=lambda-start
import "std:fmt"

fun main() {
    xp: list[int] = {5, 10, 20}
    top := xp
        .where(p -> p >= 10)
        .map(p -> p * 2)
    fmt.println(top.sum(p -> p))
}
```

`where` keeps 10 and 20, `map` doubles each value and `sum` adds 20 to 40. The program prints `60`. Change the threshold from 10 to 15 and run again. Only one number remains and the result becomes `40`.

### Chains and lambdas

In `p -> p.score`, choose any valid name for the parameter. Its type and access mode come from the called function's signature. Use `(a, b) -> a < b` for two parameters. Wrap several actions in braces and use `return` to provide a result.

```k run
import "std:fmt"

struct Player {
    score: int
}

fun bonus(p: *Player, amount: int) {
    p.score += amount
}

fun main() {
    players: list[Player] = {{score: 7}, {score: 10}, {score: 20}}
    players[0].bonus(1)
    minimum := 10
    scores := players
        .where(p -> p.score >= minimum)
        .map(p -> p.score * 2)
    fmt.println("{scores[0]} {scores[1]}")
}
```

A lambda argument can read a local variable such as `minimum` for the duration of a synchronous call. You cannot store this lambda, send it to another task or modify the captured value. A lambda without captures can be stored in a variable of type `fun(...)`.

### Block lambdas

A block lambda can declare locals, test conditions and explicitly return a result. The example only reads the outer variable `bonus`. Try increasing it from 3 to 8.

```k run id=lambda-block
import "std:fmt"

fun main() {
    scores: list[int] = {4, 9}
    bonus := 3
    result := scores.map(n -> {
        total := n + bonus
        if total > 10 {
            return 10
        }
        return total
    })
    for n in &result {
        fmt.println(n)
    }
}
```

### Two lambda parameters

Enclose multiple parameters in parentheses. Store a lambda without captures in a variable with an explicit type. Change `>` to `<` to reverse the comparison.

```k run id=lambda-pair
import "std:fmt"

fun main() {
    wins: fun(int, int) -> bool =
        (a, b) -> a > b
    fmt.println(wins(8, 5))
}
```

### Mutating elements with each

`each` gives mutable access to the current element. Use `any` to check whether at least one item matches and `all` to check every item. In this example the first test returns `true` and the second returns `false`.

```k run id=lambda-each
import "std:fmt"

struct Player {
    coins: int
}

fun main() {
    team: list[Player] = {
        {coins: 4}, {coins: 9}
    }
    bonus := 2
    team.each(p -> p.coins += bonus)
    up := team.any(p -> p.coins > 8)
    all := team.all(p -> p.coins > 8)
    fmt.println("{up} {all}")
}
```

### Filtering in place

Call `retain` to change `xp` itself. It keeps the elements that pass the predicate in their original order. Here `5` is removed and `each` doubles the remaining `10` and `20`.

```k run id=lambda-retain
import "std:fmt"

fun main() {
    xp: list[int] = {5, 10, 20}
    xp
        .retain(p -> p >= 10)
        .each(p -> p *= 2)
    fmt.println(xp)
}
```

The program prints `[20, 40]`. Remove `each` and it prints `[10, 20]`. Both operations mutate the list in place and return nothing. To preserve the original, save the output of `where` and `map` in a new variable as in the [first example](https://aamorous.github.io/Kontur/en.html#lambda-start).

With `retain(…).each(…)` the action runs immediately after each successful test, before the next element is tested. To finish all tests before any mutation, call the operations separately on `xp`.

`retain` requires a whole mutable `list[T]` with ordinary layout. It reuses the buffer and keeps `cap`. Finish using any slices first because the length can change.

### Invalid captures

Check this program. The compiler flags the attempted write to the outer variable `total`. Replace the last three lines of `main` with `total := items.sum(x -> x)` and `fmt.println(total)`. Check the program again.

**Expected compile error**

```k error id=lambda-capture
import "std:fmt"

fun main() {
    items: list[int] = {1, 2, 3}
    total := 0
    items.each(x -> total += x)
    fmt.println(total)
}
```

### Chaining your own functions

In `start.twice(f)`, `start` is the first argument of `twice(start, f)`. This convention is called UFCS. Pass the result directly into another function. Here 5 becomes 20 and then 23.

```k run id=ufcs-chain
import "std:fmt"

fun twice(n: int, step: (int) -> int) -> int {
    first := step(n)
    return step(first)
}

fun add(n: int, delta: int) -> int {
    return n + delta
}

fun main() {
    start := 5
    value := start
        .twice(x -> x * 2)
        .add(3)
    fmt.println(value)
}
```

### Functions as values

A type alias lets you reuse a long signature. It preserves parameters, the return type and the rules for borrowing.

```k run id=function-type-alias
import "std:fmt"

type Action = (int) -> int

fun twice(n: int, step: Action) -> int {
    first := step(n)
    return step(first)
}

fun main() {
    bonus := 3
    result := 5
        .twice(n -> n + bonus)
    fmt.println(result)
}
```

A function type can use the short form `(int) -> int`. Name it with `type Action = (int) -> int` and declare `step: Action`. The full form `fun(int) -> int` is also valid. Other examples include `fun(*Enemy)` and `fun()`. Write multiple results as `on_load: fun(&string) -> Level, int`. A fallible function uses `fun(&string) -> Level or string` or `fun(&string) -> (Level, int) or string`. The next named parameter delimits callback results in `fun run(cb: fun(&string) -> int or string, x: int)`. Group nested types to resolve ambiguous commas, as in `fun(&(fun() -> int), &string) -> int or string`. Use a named function or an inline `fun(...) { }` expression. Such functions can read their parameters and globals and store no captured state.

Pass context explicitly. With `on_click: fun(*Game)`, call `b.on_click(*game)`. The signature shows what the callback may change.

Creating or storing a function value never calls it. For borrow and thread safety checks, the compiler tracks which functions may actually run through a callback. Unrelated values of the same type do not affect known calls such as `thread run(noop)`. An unknown origin leads to conservative checks. Origins may be combined when several calls supply the same parameter.

```k run
import "std:fmt"
import "std:sort"

struct Button {
    text: string
    on_click: fun()
}

fun start() {
    fmt.println("start!")
}

fun twice(x: int) -> int {
    return x * 2
}

fun main() {
    b: Button = {text: "Start", on_click: start}
    b.on_click()
    ops: list[fun(int) -> int]
    ops.push(twice)
    ops.push(fun(x: int) -> int {
        return -x
    })
    for op in &ops {
        fmt.print("{op(5)} ")
    }
    fmt.println("")
    hp: list[int] = {30, 10, 20}
    sort.by(*hp, fun(a: int, b: int) -> bool {
        return a > b
    })
    fmt.println("{hp[0]} {hp[1]} {hp[2]}")
}
```

Calling an empty function value, such as an uninitialized field, causes a panic.

When a comparison needs context such as the hero's position, pass the context to `sort.with`. The comparator receives it as the third parameter.

```k run
import "std:fmt"
import "std:math"
import "std:sort"

struct Enemy {
    name: string
    pos: vec2
}

fun main() {
    hero := vec2{0, 0}
    es: list[Enemy] = {{name: "wolf", pos: {5, 0}}, {name: "fox", pos: {1, 1}}, {name: "hedgehog", pos: {0, 3}}}
    sort.with(*es, hero, fun(a: &Enemy, b: &Enemy, at: &vec2) -> bool {
        return math.distance(a.pos, at) < math.distance(b.pos, at)
    })
    for e in &es {
        fmt.print("{e.name} ")
    }
    fmt.println("")
}
```

### Functions in practice

#### A parameter of type &T permits reading and *T permits mutation
**Expected compile error**

```k error
fun heal(hp: &int) {
    hp += 10
}

fun main() {
    hp := 5
    heal(hp)
}
```
```k run
import "std:fmt"

fun heal(hp: *int) {
    hp += 10
}

fun main() {
    hp := 5
    heal(*hp)
    fmt.println("{hp}")
}
```

#### Mark a mutable argument with * at the call site
**Expected compile error**

```k error
fun clear_all(nums: *list[int]) {
    nums.clear()
}

fun main() {
    nums: list[int] = {1}
    clear_all(nums)
}
```
```k run
import "std:fmt"

fun clear_all(nums: *list[int]) {
    nums.clear()
}

fun main() {
    nums: list[int] = {1}
    clear_all(*nums)
    fmt.println("{nums.len}")
}
```

#### Return a value on every path
**Expected compile error**

```k error
fun sign(x: int) -> int {
    if x > 0 {
        return 1
    } else if x < 0 {
        return -1
    }
}

fun main() {
    _ = sign(2)
}
```
```k run
import "std:fmt"

fun sign(x: int) -> int {
    if x > 0 {
        return 1
    } else if x < 0 {
        return -1
    }
    return 0
}

fun main() {
    fmt.println("{sign(2)} {sign(0)}")
}
```

#### Supply an argument for every parameter without a default
**Expected compile error**

```k error
fun area(w: int, h: int) -> int {
    return w * h
}

fun main() {
    a := area(2)
}
```
```k run
import "std:fmt"

fun area(w: int, h: int = 1) -> int {
    return w * h
}

fun main() {
    fmt.println("{area(2, 3)} {area(2)} {area(w: 4, h: 5)}")
}
```
