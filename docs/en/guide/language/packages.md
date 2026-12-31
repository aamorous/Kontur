## Packages and visibility

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#packages) · [All chapters](../../doc.md)

Group multiple imports in one block, one path per line. A file can combine individual imports and blocks.

```k run
import (
    "std:fmt"
    "std:strings"
)

fun main() {
    fmt.println("{strings.trim("  Kontur  ")}")
}
```

Aliases precede package paths or C headers. For example, `g "./geom"` allows `g.rect(2, 3)`, and `codec "std:json"` allows `codec.encode(value)`. The built-in names `task`, `thread` and `build` keep their meaning. Commas or semicolons can separate paths on one line. The formatter places them on individual lines and keeps order and comments.

A package is a directory. Its `.k` files share package declarations. Imports are local to each file and `file` limits a declaration to the current file. Import by path with `import "./geom"`, by name with `import "geom"` or by origin with `import g "engine:geom"`. Use `geom.Rect` and `geom.area(r)` or `g.Rect` and `g.area(r)`. See [import paths](https://aamorous.github.io/Kontur/en.html#toml).

**Only public declarations are visible outside the package.** Use `pub fun name`, `pub struct Name`, `pub const Name` or `pub count: int = 0`. For a group of fields use `pub w, h: f64`. The default visibility is package-wide.

```k
// geom/shapes.k
package geom

pub struct Rect {
    pub w, h: f64             // visible outside the package
    cache: f64                // private to geom
}

pub enum Format {
    A4
    A3
}

pub const PI = 3.14159
pub made: int = 0             // read-only outside the package

pub fun rect(w: f64, h: f64) -> Rect {
    made += 1
    return Rect{w: w, h: h, cache: w * h}
}

fun check(r: &Rect) -> bool {     // internal
    return r.cache > 0
}
```

Other packages can use `geom.rect(2, 3)`, `r.w`, `geom.made` and `geom.Format.A3`. Calls to `geom.check(r)`, access to `r.cache` and writes to `geom.made` are rejected. Both `geom.Rect{}` and `geom.Rect{w: 2, h: 3}` leave `cache` at zero. `geom.Rect{2, 3, 6}` fails because its third argument sets the private field. Use `geom.rect(2, 3)` to compute the area and increment `geom.made`.

- A package controls access to its implementation. For example, callers use the functions provided for `net.Conn` to work with a connection.
- A generic function can call operations supplied by its type argument. For example, `coll.names(s)` can resolve a local `name(x)` supplied by the program. It may also use private functions of its own package. An explicit reference to `foreign.helper(...)` still requires `pub`.

- Standard packages expose their documented declarations. A package imported from a C header exposes the header's declarations.

### File-local declarations

Use `file` before a declaration, as in `file fun init`, `file struct State`,
`file enum Mode`, `file union Event`, `file distinct Id: int`, `file const LIMIT = 32`,
`file state: State = {}`. Fields follow ordinary package and `pub` visibility rules.

```k run
import "std:fmt"

file struct State {
    frames: int
}

file state: State

file fun init() {
    state = {}
}

file fun update() {
    state.frames += 1
}

fun main() {
    init()
    update()
    fmt.println("{state.frames}")
}
// output:
// 1
```

Another file in the package may declare its own `file fun init()` and `file struct State`. Those names remain hidden from neighboring files, including in language-server results. A package function may use private state internally. Its signature and public fields must keep file-local types private. Generic specialization preserves the identity of a file-local argument type. The word `file` is contextual and remains valid as a parameter or variable name.
