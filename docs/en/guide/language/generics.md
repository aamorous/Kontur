## Generics

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#generics) · [All chapters](../../doc.md)

Put `[T]` after the name in `fun zeros[T](n: int) -> list[T]` or `struct Stack[T] { items: list[T] }`. Kontur generates a specialization for each set of types and checks the body for each one. State a requirement explicitly with a constraint such as `[T: has area]`.

A parameter `const N: int` accepts a constant integer. The buffer size becomes part of its type, so `Buffer[f32, 16]` and `Buffer[f32, 32]` differ.

```k run
import "std:fmt"

struct Buffer[T, const N: int] {
    items: T[N]
}

fun extent[T, const N: int](items: T[N]) -> int {
    return N
}

fun main() {
    buffer: Buffer[f32, 16]
    fmt.println("{extent(buffer.items)} {size_of(Buffer[f32, 32])}")
}
```

Only `int` constant parameters are currently supported. Kontur infers `N` directly from `T[N]`. For `T[N + 1]`, provide `N` explicitly or bind it through another argument. The compiler does not solve equations for sizes. Ordinary arrays require a positive length.

Overload selection uses the first parameter. Generic patterns with the same name must be disjoint. A `has` constraint, the remaining parameters or declaration order cannot resolve overlap. The patterns `list[T]` and `pool[T]` are disjoint. A matching concrete overload takes precedence over a generic one.

**Expected compile error**

```k error
fun kind[T](value: &T) -> int {
    return 1
}

fun kind[U](value: &list[U]) -> int {
    return 2
}

fun main() {}
```

Specify a type explicitly with `zeros[int](2)`. If arguments do not determine it, the compiler uses the expected result type, including nested types.

```k run
import "std:fmt"

fun zeros[T](n: int) -> list[T] {
    xs: list[T]
    for i in 0..n {
        z: T
        xs.push(z)
    }
    return xs
}

fun main() {
    a := zeros[int](2)
    b: list[f32] = zeros(3)
    fmt.println("{a.len} {b.len} {b[0]}")
}
```

```k run
import "std:fmt"

struct Stack[T] {
    items: list[T]
}

fun push[T](s: *Stack[T], x: T) {
    s.items.push(x)
}

fun pop[T](s: *Stack[T]) -> T? {
    return s.items.pop()
}

fun biggest[T](a, b: &T) -> T {
    return a > b ? a : b
}

fun main() {
    s: Stack[string]
    push(*s, "a")
    push(*s, "b")
    top := pop(*s) or "-"
    fmt.println("{top} {biggest(3, 8)} {biggest(2.5, 1.5)}")
}
```

`[T: has area]` requires a field named `area` or a function `area(x: T)`. Lists, strings and maps satisfy `has len`. Combine requirements as `[T: has name, has area]`. The compiler still checks each specialized body. A missing requirement produces a diagnostic at the call site naming the type and missing field or function.

```k run
import "std:fmt"

struct Circle {
    r: f64
}

fun area(c: &Circle) -> f64 {
    return 3.0 * c.r * c.r
}

fun total[T: has area](shapes: &list[T]) -> f64 {
    sum := 0.0
    for s in &shapes {
        sum += area(s)
    }
    return sum
}

fun main() {
    cs: list[Circle] = {{r: 1.0}, {r: 2.0}}
    fmt.println("{total(&cs)}")                   // 15.0
}
```

Without `has`, the diagnostic points to the calling expression and the location in the generic body.

**Expected compile error**

```k error
struct Line {
    len: int
}

struct Square {
    side: int
}

fun area(s: &Square) -> int {
    return s.side * s.side
}

fun total[T](items: &list[T]) -> int {
    t := 0
    for x in &items {
        t += area(x)
    }
    return t
}

fun main() {
    ls: list[Line]
    x := total(&ls)
}
```
