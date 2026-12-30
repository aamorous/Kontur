## How Kontur works

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#status) · [All chapters](../../doc.md)

A `.k` file contains functions, type declarations and imports. Execution starts in `main`. The command `kontur run` checks types and lifetimes, generates C, compiles the program and runs it. Use `kontur build` to create an executable.

```k run id=first-function
import "std:fmt"

fun area(width, height: int) -> int = width * height

fun main() {
    pixels := area(320, 240)
    fmt.println("Pixels per frame: {pixels}")
}
```

An expression after `=` supplies a function's return value. Inside braces, write `return pixels`. Here the compiler infers `int` for the local variable `pixels` from the function's return type.

- [Memory](https://aamorous.github.io/Kontur/en.html#ownership). Each list has an owner. Pass `&items` for reading or `*items` for mutation. The compiler tracks borrow lifetimes and inserts cleanup on normal exits from the scope.
- [Errors](https://aamorous.github.io/Kontur/en.html#errors). A function returning `int or string` can succeed with `ok 42` or fail with `fail "no data"`. The caller handles the two outcomes.
- [Tasks](https://aamorous.github.io/Kontur/en.html#tasks). A call prefixed with `task` gives work to the scheduler. Use channels to exchange data.
- [Safety boundaries](https://aamorous.github.io/Kontur/en.html#safety). Raw pointers and some external calls require `unsafe`. Check the external code separately.

**How examples are checked.** During a book build, `kontur self docs` compiles and runs marked programs. It checks examples that should fail compilation or panic separately. Some examples require a specific platform. The [language specification](https://aamorous.github.io/Kontur/en/reference/SEMANTICS.html) covers the rules in detail.
