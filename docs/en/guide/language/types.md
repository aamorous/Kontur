## Structs, enums and unions

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#types) · [All chapters](../../doc.md)

### struct

```k run
import "std:fmt"

struct Vec {
    x, y: f64
}

struct Unit {
    name: string
    hp: int
    pos: Vec
    tags: list[string]
}

fun main() {
    u: Unit = {name: "Anna", pos: {x: 1, y: 2}}
    u.tags.push("hero")
    u2 := Unit{name: "Orc", hp: 30}           // name the type if it cannot be inferred
    fmt.println("{u.name} {u.hp} {u.pos.x} {u.tags.len} | {u2.name} {u2.hp}")
    debug(u)
}
```

- Choose named fields such as `{name: "Anna"}` or positional fields such as `{1, 2}`. Keep one style per literal.
- A struct with a string or owned container moves. Use `.clone()` for an independent copy if every field supports cloning. A resource with a custom `@drop` cannot be copied or cloned automatically. Provide a function to duplicate it explicitly. See [resource cleanup](https://aamorous.github.io/Kontur/en.html#drop).
- If each field supports equality, `==` and `!=` compare the fields by value. This includes strings, lists, arrays, optionals and unions. Hashability is a separate property. A struct containing a string can be a map key. A struct containing a list or a resource cannot.

### Enums and sets

Put each `enum` or `union` variant on its own line without a comma. Running `kontur fmt` converts older comma-separated declarations. A type such as `map[string, int]` keeps its internal comma.

```k run
import "std:fmt"

enum Button {
    Left
    Right
    Jump
    Run
}

fun main() {
    b := Button.Jump
    fmt.println("{b} {int(b)}")              // An enum prints by name.
    held: set[Button]
    held += Button.Jump                     // Add a value. Use -= to remove it.
    held += Button.Run
    combo: set[Button] = {Button.Run, Button.Jump}
    if combo - held == {} {                 // Every button in the combination is pressed.
        fmt.println("combo!")
    }
    if held.has(Button.Left) {
        fmt.println("left")
    }
    for x in &held {
        fmt.print("{x} ")
    }
    fmt.println("({held.len})")
}
```

A `set[E]` uses one bit per enum value in a single integer, with up to 64 values. Use `|` for union, `&` for intersection, `-` for difference and `s.has(x)` for membership. The keyword `in` belongs to `for`.

Convert a number with `Button(n)`. Ordinary variants start at zero. An unknown numeric value causes a panic or a compile error for a constant. As a result a switch or set cannot encounter an invalid enum value.

File formats and network protocols can use explicit variant numbers and a storage type such as `u32`. An unnumbered variant follows the previous number by one. Use `for x in &Format` to iterate over values. `Format(n)` checks for a declared value. Enums with explicit numbers cannot be used as bit sets.

```k run
import "std:fmt"

enum Format u32 {
    RGBA8 = 37
    BGRA8 = 44
    D32 = 126
}

fun main() {
    f := Format.BGRA8
    fmt.println("{f} {int(f)} {size_of(Format)}")
    for x in &Format {
        fmt.print("{x}={int(x)} ")
    }
    fmt.println("{Format(126)}")
}
```

### union

A union compares the tag and the active value with `==` and `!=`, ignoring padding. `u.get(T)` returns `T?`. On a match, `u.take(T, replacement)` moves out the payload and stores a replacement union. On a mismatch the union stays intact and the call returns `none`. Ordinary unions have no empty state. Write `if v := &u.get(T)` to borrow or `if v := *u.get(T)` to mutate the payload. For enums, `Mode.parse(number)` and `Mode.parse("Name")` return `Mode?`. An invalid `Mode(x)` still panics.

```k run
import "std:fmt"

enum Mode {
    Idle
    Run
}

union Payload {
    int
    bool
}

fun main() {
    p: Payload = 42
    n := p.get(int) or 0
    mode := Mode.parse("Run") or Mode.Idle
    missing := Mode.parse(99)
    fmt.println("{n} {mode} {missing == none}")
}
```

A union stores one of several types and a tag that identifies the active type. In `switch v in x`, each branch sees `v` with the matching type.

```k run
import "std:fmt"

struct Pressed {
    button: string
}

struct Moved {
    x, y: int
}

struct Quit {}

union Event {
    Pressed
    Moved
    Quit
}

fun show(e: &Event) {
    switch v in e {
    case Pressed:
        fmt.println("pressed {v.button}")
    case Moved:
        fmt.println("mouse: {v.x}, {v.y}")
    case Quit:
        fmt.println("quit")
    }
}

fun main() {
    events: list[Event]
    events.push(Pressed{button: "Start"})     // the variant converts to Event
    events.push(Moved{x: 3, y: 4})
    events.push(Quit{})
    for e in &events {
        show(e)
    }
    missing: Event? = none
    if e := missing {
        show(&e)
    } else {
        fmt.println("nothing")
    }
    m: Event = Moved{x: 1, y: 1}
    switch v in *m {                         // modify the active value
    case Moved:
        v.x = 100
    default:
    }
    show(&m)
}
```

While a `case` borrows the payload, replacing the union would change its active variant. The compiler rejects this.

### Type tests with is

`value is Type` returns a `bool`. For a union it tests the active variant.

```k run
import "std:fmt"

union Value {
    int
    string
}

fun main() {
    value: Value = "hello"
    fmt.println("{value is string} {value is int}")
    if value is string {
        fmt.println("a string")
    }
    switch item in value {
    case int:
        fmt.println("number: {item}")
    case string:
        fmt.println("string: {item}")
    }
}
```

An ordinary value must match the exact type without numeric widening. Borrowing preserves that type. Both a string and a read-only borrow satisfy `is string`. A `distinct` type retains its own identity.

```k run
fun main() {
    n: i8 = 7
    assert(n is i8 && !(n is int))
    values: list[int] = {1, 2}
    assert(values is list[int] && !(values is list[string]))
    maybe: int? = none
    assert(maybe is(int?))
}
```

`is` leaves the value in place without copying, extracting a variant or narrowing a variable inside an `if`. Use `switch item in value` or `value.get(Type)` to extract a payload. The union type itself also matches, so `value is Value` is `true`. Nested unions, optionals, boxes and results stay wrapped. For example, `maybe is int` is false even if the optional holds an integer. Use `if n := maybe` to check for presence. Testing a result type still leaves its `ok` and `fail` outcomes to be handled.

`is` has comparison precedence. Write `value is int && ready`. Parenthesize optional, result and function types on the right, as in `value is (int?)`,

`value is (int or string)`, `callback is (fun() -> int)`.
`value is int ? a : b` is an ordinary conditional expression. The left operand runs exactly once even if the answer is statically known. The operators `&&` and `||` still short-circuit.

`is` is contextual. Existing functions and fields named `is` remain valid, as in `scene.is(context, "menu")`.

### Distinct types and memory layout

Write `distinct Name: BaseType`. The colon is required, including in `pub distinct` and `file distinct`.

The native C backend supports @align(16). The browser compiler cannot guarantee this alignment.

```k run native requires=The native C backend supports @align(16). The browser compiler cannot guarantee this alignment.
import "std:fmt"
import "std:math"

distinct Meters: f64
distinct Seconds: f64

@packed
struct Header {
    tag: u8
    size: u32
}

@align(16)
struct Uniforms {
    light: vec3
    power: f32
}

struct Vertex {
    pos: vec3
    uv: vec2
}

fun main() {
    d: Meters = 100
    t := Seconds(9.58)
    fmt.println("{f64(d) / f64(t):.2} m/s")
    fmt.println("{size_of(Header)} {align_of(Uniforms)} {size_of(Vertex)} {offset_of(Vertex, uv)}")
    fmt.println("{math.bits(f32(1)):x}")
}
```

- `distinct` gives the same representation a separate type. Converting between meters and seconds requires an explicit cast. The same principle works for vectors such as `distinct Color: vec4` and handles such as `distinct MeshId: handle[Mesh]`. The handle works with its own pool. Distinct numbers retain their types in arithmetic, comparisons, generic calls and overload selection. Convert to the base type explicitly. A matching literal may take the expected distinct type directly.

- `@packed` removes gaps for file or network layouts. Read or write unaligned fields directly, without passing them through `*`. Use `@align(N)` for an address divisible by N, for example in a GPU uniform buffer.
- An annotation applies to the following declaration. Use `@packed` and `@align(N)` on structs and `@drop`, `@safe`, `@inline`, `@discardable` or `@test` on functions. Repeated annotations, extra arguments and invalid targets are errors. Alignment must be a power of two up to 4096.

- On a field, `@align(64)` starts it at a 64-byte boundary. This can separate counters on machines with 64-byte cache lines, as in `struct Stats { @align(64) hits: atomic[int] ... }`.
- `size_of`, `align_of` and `offset_of` are compile-time constants. Use them to check Vulkan vertex layouts.

**Expected compile error**

```k error
distinct Meters: f64
distinct Seconds: f64

fun main() {
    d: Meters = 100
    t: Seconds = 9.58
    x := d + t
}
```

Use distinct types for interface units too. Specify a touch target in millimeters and draw it in pixels. Keep the conversion in one function that knows the screen density.

```k run
import "std:fmt"

distinct Px: f32
distinct Mm: f32
distinct Dpi: f32

fun to_px(m: &Mm, dpi: &Dpi) -> Px {
    return Px(f32(m) / 25.4 * f32(dpi))
}

fun to_mm(p: &Px, dpi: &Dpi) -> Mm {
    return Mm(f32(p) * 25.4 / f32(dpi))
}

struct Button {
    x, y: Px
    w, h: Px
}

fun main() {
    phone: Dpi = 440
    finger: Mm = 9
    side := to_px(finger, phone)
    b := Button{x: 16, y: 16, w: side, h: side}
    b.x += side / 2
    gap := Px(8)
    total := b.w * 3 + gap * 2
    fmt.println("finger {f32(finger)} mm = {f32(side):.0} px at {f32(phone)} dpi")
    fmt.println("three buttons with gaps: {f32(total):.0} px = {f32(to_mm(total, phone)):.1} mm")
    fmt.println("{b.x > side} {f32(b.x):.1}")
}
```

- Within one type, use `Px + Px`, `Px * 3`, `Px / 2` and comparisons. Literals work directly in `gap: Px = 8` and `{x: 16}`.
- `Px + Mm` and `Meters + Seconds` are errors. Convert with `f32(p)` or construct a pixel value with `Px(x)`.
- Other useful distinctions are tiles and pixels, gold and experience, radians and degrees, or an entity ID and a count.

**Expected compile error**

```k error
distinct Px: f32
distinct Mm: f32

fun main() {
    margin: Mm = 4
    x: Px = 100
    x += margin
}
```

### Structs, enums and unions in practice

#### Only declared fields can appear in a struct
**Expected compile error**

```k error
struct Hero {
    name: string
    hp: int
}

fun main() {
    h: Hero = {name: "Anna", mana: 5}
}
```
```k run
import "std:fmt"

struct Hero {
    name: string
    hp: int
    mana: int
}

fun main() {
    h: Hero = {name: "Anna", mana: 5}
    fmt.println("{h.name} {h.hp} {h.mana}")
}
```

#### Qualify enum variants with their type, as in Dir.Up. In a case, use Up.
**Expected compile error**

```k error
enum Dir {
    Up
    Down
}

fun main() {
    d := Up
}
```
```k run
import "std:fmt"

enum Dir {
    Up
    Down
}

fun main() {
    d := Dir.Up
    switch d {
    case Up:
        fmt.println("up")
    case Down:
        fmt.println("down")
    }
}
```

#### Cover every union variant in a switch or supply a default branch
**Expected compile error**

```k error
struct Rect {
    w, h: f64
}

struct Circle {
    r: f64
}

union Shape {
    Rect
    Circle
}

fun main() {
    s: Shape = Rect{w: 2, h: 3}
    switch v in s {
    case Rect:
    }
}
```
```k run
import "std:fmt"

struct Rect {
    w, h: f64
}

struct Circle {
    r: f64
}

union Shape {
    Rect
    Circle
}

fun area(s: &Shape) -> f64 {
    switch v in s {
    case Rect:
        return v.w * v.h
    case Circle:
        return 3.14 * v.r * v.r
    }
    return 0
}

fun main() {
    fmt.println("{area(Rect{w: 2, h: 3})} {area(Circle{r: 1})}")
}
```
