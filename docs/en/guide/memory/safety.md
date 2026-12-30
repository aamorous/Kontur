## Memory safety

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#safety) · [All chapters](../../doc.md)

Kontur infers lifetimes. The following checks apply in safe code. An `unsafe` block places additional responsibility on the programmer.

- **A borrow must stay within its source lifetime.** Both `v := &s[0..4]` and `v := s[0..4]` borrow bytes. Clone the slice to keep an independent string.
- **Keep the source stable while reading a borrow.** A `push` may relocate a buffer.
- **Preserve the collection during iteration.** Mutate individual elements through `for x in *nums`.
- **Use multiple readers or a single writer.** Overlapping read and write borrows are rejected. A copyable argument is passed by value, so `reset(*nums, nums[0])` can work for numbers. For an independent string, use an explicit copy as in `s.push(s.clone())`.
- **Indices are checked.** Out-of-bounds access and division by zero can cause a panic. The runtime also reports detected stack overflows.
- **Cross-task sharing has restrictions.** Transfer owned data to a task or thread and use synchronization primitives such as `chan`, `mutex` and `atomic` for shared state.

**Expected compile error**

```k error
import "std:fmt"

fun main() {
    s := "hello"
    v := &s[0..4]
    s.push("!")
    fmt.println("{v}")
}
```

**Expected compile error**

```k error
import "std:fmt"

fun name() -> string {
    s: string = "temporary"
    s.push("!")
    return s
}

fun main() {
    v := &name()[0..4]
    fmt.println("{v}")
}
```

```k run
struct Item {
    name: string
}

fun reset(items: *list[Item], keep: &Item) {
    items.clear()
    items.push({name: (keep.name).clone()})       // keep the name until items is cleared
}

fun main() {
    items: list[Item]
    items.push({name: "sword"})
    reset(*items, (items[0]).clone())
}
```

Native `kontur test` runs normally use AddressSanitizer and UBSan. A detected double free or out-of-bounds access fails the test even when the output looks correct. Leak detection depends on platform and sanitizer settings. On macOS the default is off.
