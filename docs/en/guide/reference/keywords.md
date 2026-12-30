## Keywords

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#keywords) · [All chapters](../../doc.md)

| Word or symbol | Use |
|---|---|
| `fun struct enum union distinct const` | Declarations such as `fun name(...)` or `struct Name { }` |
| `import package pub` | Packages. Use `pub` before a declaration to expose it to other packages. |
| `if else for in switch case default part` | Control flow. A `part switch` intentionally handles only some values. |
| `return break continue defer errdefer or` | Exits and cleanup, including `f()?`, `x or break` and `break label` |
| `&` | Read-only parameter `part: &T`, local borrow `part := &source` and return type `-> &T` with the source inferred from the body |
| `task select parallel lock` | Concurrency with `select`, `parallel for` and `lock *m { }`. A `group` block waits for its tasks. |
| `when` | Choose a branch at compile time for a platform or build setting. |
| `unsafe extern export` | Native code and C interoperability |
| `true false none` | Boolean values and an absent optional |
| `ok value fail error` | Success and failure variants of `T or E` |
| `is` | A contextual type test such as `value is Type`. Ordinary identifiers named `is` still work. |
