## Variables and types

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#vars) · [All chapters](../../doc.md)

Write the name first, then its type. Use `:=` to infer the type from a value.

```k run
import "std:fmt"

fun main() {
    hp: int = 100          // explicit type
    speed := 2.5           // inferred as f64
    name := "Fox"          // static string view
    alive := true
    a, b := 1, 2           // declare two variables at once
    hp -= 30
    fmt.println("{name}: {hp} hp, speed {speed}, alive: {alive}, {a + b}")
}
```

| Type | Meaning |
|---|---|
| `int` | Signed 64-bit integer. Explicit widths are `i8 i16 i32 i64` and `u8 u16 u32 u64`. |
| `f32`, `f64`, `f16` | Floating point. Decimal literals default to `f64`. Use `f16` for storage, such as vertices or textures. Arithmetic uses `f32`. |
| `bool` | `true`, `false` |
| `string` | A UTF-8 string. Use `&` to [borrow the bytes](https://aamorous.github.io/Kontur/en.html#string-copies). |
| `rune` | A Unicode code point such as `'π'`. |
| `T?` | A value or `none`. |
| `T or E` | Success with `ok T` or failure with `fail E`. |
| `list[T]`, `T[N]`, `map[K, V]`, `set[E]` | A list, fixed array, map or set of enum values. |
| `pool[T]`, `handle[T]`, `box[T]` | An entity pool and its handles, or a separately allocated value. |
| `vec2 vec3 vec4 mat2 mat3 mat4 quat`, `ivec2 ivec3 ivec4` | `f32` vectors and matrices, a quaternion, and `i32` vectors. |
| `chan[T]`, `task[T]`, `mutex[T]`, `atomic[T]`, `thread[T]` | Task and thread primitives. |
| `arena` | Memory released as one unit. |
| `ptr[T]` | A raw C pointer for use in `unsafe` code. |

Lossless widening is implicit for `i8`, `i16`, `i32`, `u8`, `u16` and `u32` to `int` and for `f16` → `f32` → `f64`. This works in assignments, arguments, results, containers, arithmetic and comparisons. Mixed small integers share the type `int`. Narrowing, changing signedness, converting between integers and floats, and converting distinct types require explicit casts such as `i32(n)`, `f32(n)` and `int(x)`. A `u64` may exceed the range of `int`, so the compiler never converts it automatically. A `rune` is a separate type.

**Expected compile error**

```k error
fun main() {
    n := 3
    x: f32 = 1.5
    y := n * x
}
```

### Numbers

Use `_` between digits (`1_000`, `1.2_5`, `1e1_0`) or once after `0x` (`0x_FF`). After `e` and an optional sign, include at least one digit. The forms `1e`, `1e-`, `1__2` and `12_` are invalid.

Write the smallest `int` as a single literal. An integer literal in a `f32` or `f64` context converts from its numeric magnitude and keeps its sign.

```k run
import "std:fmt"

fun main() {
    minimum: int = -9223372036854775808
    large: f64 = 18446744073709551615
    negative: f64 = -9223372036854775808
    fmt.println("{minimum} {large > 0} {negative < 0}")
}
```

```k run
import "std:fmt"

fun main() {
    fmt.println("{7 / 2} {7 % 3} {-7 % 3} {7.0 / 2}")
    big: u8 = 250
    big += 10                          // unsigned arithmetic wraps, so 260 becomes 4
    mask := 0xff
    million := 1_000_000
    fmt.println("{big} {mask} {million}")
    x := 2.9
    fmt.println("{int(x)} {f32(1) / 3}")
}
```

- Signed overflow in `kontur run`, tests and `--debug` causes a panic that reports the operands. In a regular release build signed arithmetic wraps, which allows vectorization. Both behaviors are defined.
- Unsigned integers from `u8` to `u64` always wrap. This is useful for hashes and random numbers.
- Arithmetic uses the original width before widening. For `x: u8 = 255`, `int(x + 1)` yields `0` and `int(-x)` yields `1`. Negation also wraps in a release build. With `x: i8 = -128`, `int(-x)` remains `-128`. Development builds report overflow.

- To wrap explicitly in every build, use `+%`, `-%` or `*%` and their assignment forms `+%=`, `-%=` and `*%=`.

```k run
import "std:fmt"

// FNV-1a uses wrapping arithmetic to hash a string.
fun fnv(s: &string) -> i64 {
    h: i64 = -3750763034362895579
    for i in 0..s.len {
        h = (h ^ i64(s[i])) *% 1099511628211
    }
    return h
}

fun main() {
    top: i32 = 2147483647
    fmt.println("{top +% 1} {fnv("kontur")}")
}
```
- Division by zero panics. Division by a constant zero is a compile error.
- A float-to-integer conversion like `int(x)` truncates toward zero and clamps out-of-range values. `NaN` becomes zero.
- An integer cast such as `u8(x)` panics on overflow in `kontur run`, tests and `--debug`. Release builds wrap. To keep the low bits in every build, use `as`. For example, `300 as u8` is 44, `-1 as u8` is 255 and `200 as i8` is -56.

```k run
import "std:fmt"

fun main() {
    n := 300
    fmt.println("{n as u8} {-1 as u8} {200 as i8} {u8(255)}")
}
```

**Expected runtime panic**

```k panic
import "std:fmt"

fun main() {
    n := 300
    fmt.println("{u8(n)}")
}
```
- String interpolation prints enough digits to read back the same float. For example, `0.1` prints as `0.1` and `0.1 + 0.2` as `0.30000000000000004`. Use `{x:.2}` to display two decimal places.
- The compiler rejects literals outside the range of their type.

**Expected compile error**

```k error
fun main() {
    b: u8 = 300
}
```

**Expected runtime panic**

```k panic
import "std:fmt"

fun main() {
    x: i32 = 2147483647
    x += 1
    fmt.println("{x}")
}
```

### Strings

Kontur stores `string` values as UTF-8. Use `s.len` for the byte count, `s[i]` for a byte and `s[a..b]` for a slice. A slice borrows its owner's bytes even when stored in an ordinary variable. Use `.clone()` for an independent string. Iterate over Unicode code points with `for c in &s`.

```k run
import "std:fmt"

fun main() {
    s := "Пуск"  // Each Cyrillic letter here uses two bytes.
    fmt.println("{s.len} bytes, first letter: {s[0..2]}")
    for c in &s {
        fmt.print("{c}.")
    }
    fmt.println("")
    msg := ("level").clone()
    msg.push(" 2")                       // append text
    msg.push('!')                        // append a code point as UTF-8
    a := "Anna"
    b := "Boris"
    fmt.println("{msg}, {msg.len}, {a < b}")         // The comparison operators use UTF-8 byte order.
    w := 5
    fmt.println("[{w:4}] [{w:-4}] [{w:04}] [{3.14159:.2}] [{255:x}] [{5:b}]")
}
```

Use `strings.compare_ru(a, b)` to sort Russian names. It returns `-1`, `0` or `1`, places `ё` after `е` and ignores case for the Russian alphabet, ASCII and the Latin pairs supported by `strings.to_lower`. It implements Russian alphabetical ordering with limited normalization. Ordinary operators continue to compare bytes.

```k run
import "std:fmt"
import "std:strings"
import "std:sort"

fun less(a, b: &string) -> bool {
    return strings.compare_ru(a, b) < 0
}

fun main() {
    names: list[string] = {"яблоко", "Ёж", "ель", "Анна"}  // Russian collation
    sort.by(*names, less)
    for name in &names {
        fmt.println(name)
    }
}
```

`strings.parse_float("1e400")` returns an error for an out-of-range number. A malformed string such as `"1e?"` gives a separate invalid-number error.

- Interpolate expressions inside `{…}`. Expressions can include strings, as in `{on ? "on" : "off"}`, `{m["KM1"]}` or `{(a + 1) * 2}`.
- `fmt.println` prints interpolated text directly. A `fail` expression uses it as the error message. Other expressions build the string in temporary memory. Use `{{` and `}}` for literal braces. A raw string like `r"\d{4}-\d{2}"` preserves backslashes and braces. A bare number in interpolation, as in `"\\d{4}"`, is rejected. Formatting options include width `{x:8}`, left alignment `{x:-8}`, zero padding `{n:04}`, precision `{f:.2}` and bases `{n:x}`, `{n:X}`, `{n:b}` and `{n:o}`.
- String concatenation with `+` would hide an allocation, so use `s.push(x)` to append or `"{a}{b}"` to build a string.
- Slice offsets are bytes. Splitting the two-byte letter `П` with `s[0..1]` panics in development builds and tests. Use `for i, c in &s` for code points and their starting byte offsets. Use `unsafe { }` to work directly with arbitrary binary data in a string.

- `fmt.print` and `fmt.println` also accept lists, arrays, maps and structs. Interpolation supports the same values.
- `fmt.println(n)` generates the same code as `fmt.println("{n}")`. Only string literals act as templates. A variable's contents print as stored, even if they contain braces.

Pass the list to `fmt.println` to see all values after `each`.
The first line reads `[2, 4, 6]`. To print one number per line, write `for el in &items { fmt.println(el) }`.

```k run id=print-aggregates
import "std:fmt"

struct Player {
    name: string
    scores: list[int]
}

fun main() {
    items: list[int] = {1, 2, 3}
    items
        .each(x -> x *= 2)
    fmt.println(items)

    player := Player{name: "Anna", scores: items}
    fmt.println(player)
    fmt.println("Score {player.scores}")

    points: map[string, int]
    points["Anna"] = 12
    fmt.println(points)
    fmt.println(points.get("Anna"))
    fmt.println(points.get("Oleg"))
}
```

The struct prints as `Player{name: "Anna", scores: [2, 4, 6]}` and the map as `{"Anna": 12}`. Entries follow iteration order, which can change after deletion. A call to `.get` returns the value if present or `none`. The last two lines are `12` and `none`. You can also print the result of `.map(x -> x * 2)` directly.

Inside collections and structs, strings appear in quotes and newlines appear as `\n`. Only `pub` fields are visible to other packages. Nested pointers display as `<ptr>`. Printing keeps values available for reuse. Multiple return values look like `("Anna", 3)`. A result displays its variant, for example `ok(3)` or `fail("empty")`.

**Expected compile error**

```k error
fun main() {
    a := "rain"
    b := a + "bow"
}
```

Interpolation builds a string in temporary memory. An ordinary variable such as `title := "score: {score}"` owns a string that survives `temp.reset()`. A short-lived borrow such as `title := &"score: {score}"` avoids copying and remains valid until the reset. The editor marks temporary construction and automatic copies. Use `{{` and `}}` or a raw string `r"…"` for literal braces.

```k run
import "std:fmt"
import "std:temp"

struct Hero {
    name: string
}

fun main() {
    score := 10
    title := "score: {score}"            // an independent string
    keep := "record: {score * 2}".clone()
    h: Hero = {name: "Alex {score}"}     // the field gets its own copy
    json := "{{\"a\": 1}}"                // Double the braces to keep them in the text.
    mood := "{score > 5 ? "high" : "low"}" // strings inside interpolation
    fmt.println("{title} | {keep} | {h.name} | {json} | {mood}")
    temp.reset()                         // Owned strings are still valid.
    assert(title == "score: 10" && keep == "record: 20")
    assert(h.name == "Alex 10" && mood == "high")
    fmt.println("{title} {keep} {h.name}")
}
```

**Expected compile error**

```k error
import "std:fmt"
import "std:temp"

fun main() {
    score := 10
    title := &"score: {score}"
    temp.reset()
    fmt.println(title)
}
```

You can call `.clone()` directly on a string literal.

```k run id=literal-clone
import "std:fmt"

fun main() {
    original: &string = "level"
    msg := "level".clone()
    msg.push(" 2")
    assert(original == "level")
    assert(msg == "level 2")
    fmt.println("{original} → {msg}")
}
```

### Zero values

Declaring a local or global variable as `x: T` gives it the initial value of its type. Integers start at zero, a `bool` at `false`, strings and lists start empty and `int?` starts as `none`. Structs, arrays and tuples initialize each field or element. An enum uses the variant numbered zero if present, otherwise the first variant. Explicit initializers such as `n: int = 0`, `items: list[int] = {}` or `value := create()` also work. Constants and `:=` declarations require a value.

The literal `{}` requests the initial state explicitly. For example, `names: list[string] = {}` creates an empty list, `hero := Hero{}` initializes all fields and `names = {}` replaces an existing list with an empty one. The compiler never calls a user-defined constructor implicitly.

A result `T or E` or a union requires an explicit variant, including inside a struct or an array. Supply `ok ...`, `fail ...` or a union variant. To represent absence, use an optional `T?` with `none`.

```k run
import "std:fmt"

struct Hero {
    name: string
    hp: int
    pos: vec2
}

fun main() {
    count: int
    ready: bool
    items: list[int]
    optional: int?
    assert(count == 0 && !ready && items.len == 0 && optional == none)
    h: Hero
    fmt.println("[{h.name}] {h.hp} {h.pos}")
    h = {name: "Anna", hp: 3}  // Omitted fields get their zero values.
    fmt.println("{h.name} {h.hp}")
}
```

A constructor that checks an invariant is an ordinary function. Call it explicitly.

```k run
struct Positive {
    value: int
}

fun positive(n: int) -> Positive {
    assert(n > 0)
    return Positive{value: n}
}

fun main() {
    a := positive(3)
    b := a
    c := a.clone()
    assert(a.value + b.value + c.value == 9)
}
```

A struct literal alone does not enforce `value > 0`. Code inside the package can still write `Positive{value: -1}`. For a public type, keep the fields private and expose a checked constructor. Other packages can omit private fields but cannot set them by name or position. They can create empty `list[Positive]`, `map[int, Positive]`, `pool[Positive]` and `Positive?` values. Both `value: Positive` and `Positive{}` create a zero value without calling the constructor. Account for this case in operations on `Positive`.

```k run
struct Counter {
    value: int
}

fun initial() -> Counter {
    return Counter{value: 7}
}
current := initial()

fun main() {
    a := initial()
    b: Counter
    c := Counter{value: 3}
    assert(current.value == 7 && a.value == 7 && b.value == 0 && c.value == 3)
}
```

`Counter{}` sets `b.value` to zero. To obtain 7, call `initial()` explicitly, including for struct fields, array elements or map entries. Nested structs also receive their default values, including private fields.

**Expected compile error**

```k error
fun main() {
    pending: int or string // pending must be initialized with ok or fail
}
```

### Multiple assignment

`a, b = b, a` swaps two values. Kontur evaluates left-side indices and keys once, then evaluates every right-side expression from left to right and finally writes from left to right. This also works for two owners. Numbers and structs containing no owned memory require no heap allocation for this operation. A nonliteral string key is copied until the statement ends. Run `kontur check --copies` to see those copies.

```k run
import "std:fmt"

fun main() {
    xs: list[int] = {10, 20}
    xs[0], xs[1] = xs[1], xs[0]
    fmt.println("{xs[0]} {xs[1]}")
    i := 0
    i, xs[i] = 1, 99             // The index is saved before i changes.
    fmt.println("{i}: {xs[0]} {xs[1]}")
    a: list[int] = {1}
    b: list[int] = {2}
    a, b = b, a                  // Move both values without cloning.
    fmt.println("{a[0]} {b[0]}")
}
```

### Constants and globals

```k run
import "std:fmt"

const MAX_HP = 100
const SIZE: u8 = 16
level := 1                     // global variable

fun next_level() {
    level += 1
}

fun main() {
    next_level()
    cells: bool[SIZE * 2]       // The array length is a constant expression.
    fmt.println("{MAX_HP} {level} {cells.len}")
}
```

Tasks, threads and `parallel for` loops cannot access mutable globals. The compiler checks the full chain of calls.

A global initializer can call a simple factory such as `current := initial()`. The body must contain one `return` that builds the result from literals, copyable arguments or other simple factories. A factory can return owned strings and containers. It cannot read globals, call external functions or callbacks, branch, loop, recurse, wait, panic explicitly or return an error or a borrow. Constants have the compile-time evaluation rules below.

### Compile-time evaluation

A `const` initializer can call an ordinary `fun`. The compiler evaluates the call during the build and stores the resulting data in the program. If the calculation depends on runtime input, compilation fails.

```k run
import "std:fmt"

fun grayscale() -> u32[256] {
    palette: u32[256]
    for i in 0..palette.len {
        c := u32(i)
        palette[i] = 0xff000000 | (c << 16) | (c << 8) | c
    }
    return palette
}

const GRAYSCALE = grayscale()  // The binary already contains all 256 colors.

fun main() {
    fmt.println("{GRAYSCALE[0]} {GRAYSCALE[255]}")
}
```

Compile-time evaluation supports numbers, `bool`, enums, string literals, arrays, structs with no owned storage, tuples, conditions, loops and recursive calls. I/O, external functions, pointers, mutable globals and allocation are unavailable. Write `const fun` to check these restrictions even before a function is used in a constant. The limits per constant are one million steps, 128 nested calls and 16 MiB of temporary data.

Release builds can also fold calls in ordinary code. With `fun square(n: int) -> int = n * n`, the compiler can replace `square(10)` with `100`. The program must evaluate `square(args.len)` at runtime. Complex expressions may also remain in the executable.

### Variables and types in practice

#### Use an explicit cast when a conversion can lose information
**Expected compile error**

```k error
fun main() {
    n := 3
    speed: f32 = 1.5
    d := n * speed
}
```
```k run
import "std:fmt"

fun main() {
    n := 3
    speed: f32 = 1.5
    d := f32(n) * speed
    fmt.println("{d}")
}
```

#### Use push or interpolation to join strings
**Expected compile error**

```k error
fun main() {
    name := "Fox"
    msg := "hello, " + name
}
```
```k run
import "std:fmt"
import "std:temp"

fun main() {
    name := "Fox"
    msg := ("hello, ").clone()
    msg.push(name)
    short := "{name}!"                   // an independent string
    fmt.println("{msg} {short}")
}
```

#### Borrowed interpolated strings depend on temp. Ordinary variables own their strings.
**Expected compile error**

```k error
import "std:fmt"
import "std:temp"

fun main() {
    score := 10
    title := &"score: {score}"
    temp.reset()
    fmt.println(title)
}
```
```k run
import "std:fmt"
import "std:temp"

fun main() {
    score := 10
    title := "score: {score}".clone()
    temp.reset()
    fmt.println(title)
}
```

#### A number must fit its type
**Expected compile error**

```k error
fun main() {
    level: u8 = 300
}
```
```k run
import "std:fmt"

fun main() {
    level: u16 = 300
    small: u8 = 255
    fmt.println("{level} {small}")
}
```

#### Declare once with := and assign with =
**Expected compile error**

```k error
fun main() {
    hp := 10
    hp := 20
}
```
```k run
import "std:fmt"

fun main() {
    hp := 10
    hp = 20
    fmt.println("{hp}")
}
```
