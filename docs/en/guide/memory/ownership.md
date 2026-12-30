## Values, ownership and mutation

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#ownership) · [All chapters](../../doc.md)

Local variables are mutable by default. Declare `n := 1` and then write `n += 1`. There is no `mut` keyword. A parameter of type `T` receives a value, `&T` borrows for reading and `*T` borrows for mutation. Copyable values are copied, and owned values move. The call `append(*items)` shows that the callee can change the list.

Kontur uses no garbage collector. The compiler inserts cleanup when owners leave a block, including exits through `return`, `break` and `continue`. It accounts for deferred code. Mutation cannot invalidate a borrow that is still in use.

| Type | Ordinary assignment and storage |
|---|---|
| Numbers, booleans, enums, vectors | Copy the value |
| Structs, arrays, optionals and unions of copyable types | Copy recursively |
| Owned strings, lists, maps, pools, boxes and structs containing them | Move the value, or copy explicitly with `.clone()` |
| Arenas, threads, C resources and custom `@drop` types | Follow resource ownership rules without implicit copies |

Copyability is a property of the type. A struct containing a string owns its memory. After `b := a` the old owner `a` is unavailable until you assign a new value. Use `b := a.clone()` to keep two independent values.

```k run
import "std:fmt"

struct User {
    name: string
    age: int
}

fun main() {
    a := User{name: "Ada", age: 10}
    b := a.clone()
    b.name.push("!")
    b.age = 20
    fmt.println("{a.name} {a.age}; {b.name} {b.age}")
}
```

### Copying and moving

For an owned string, `b := a` moves the value, `.clone()` creates an independent copy and `.take()` transfers the value while leaving the source empty and usable. For copyable types, assignment leaves both names available. A literal without interpolation such as `a := "Ada"` is a static read-only view. To change it, use `a := "Ada".clone()` or declare an owning context with `a: string = "Ada"`.

```k run
import "std:fmt"

fun main() {
    a := "Ada".clone()
    b := a.clone()
    a.push("!")
    fmt.println("{a} {b}")
}
```

### Borrowing without copying

Use `name := &expression` to read existing data by borrowing it. A string borrow has type `&string`. Return it with `-> &string` or use `-> &T` for a general type. You can initialize an empty borrow with `last: &string = ""` and assign another source later. Assigning a new view ends the previous borrow. A `string in arena` also has an explicit dependency on its arena.

```k run
import "std:fmt"

fun main() {
    items: list[string] = {"one", "two"}
    names := &items
    fmt.println(names[0])
    items.push("three")  // the final read of names is complete
    fmt.println(items.len)
}
```

**Expected compile error**

```k error
fun main() {
    items: list[int] = {1, 2}
    names := &items
    items.push(3)
    assert(names.len == 2)
}
```

A read-only view cannot be mutated or passed as an owner. Save a temporary owned result in a variable first. Borrowing never extends its lifetime. The checker considers branches, loops, `defer`, arena resets and changes through function calls. A list slice `items[a..b]` borrows the selected range. Clone it to own an independent list.

### Parameters and function results

Pass a value to `T`, borrow for reading with `&T` and mutate through `*T`. The old `own` modifier has been removed. If a read overlaps a write, finish reading before the call or make a copy with `.clone()`.

`-> string` returns an owned string. A result `-> &T` borrows existing data, including a string, list, struct or optional. A function may return both owned values and borrows. With a borrowed prefix, `part := prefix(text)` keeps the view and `prefix(text).clone()` creates an owner. The compiler infers the source of each borrow from the function body. In `return items[i]`, the source is `items`. You cannot return a borrow of a local owner, temporary or owned parameter. Callback signatures such as `fun(&string) -> &string` and `fun(&list[Item]) -> &Item` preserve this contract. With an unknown callback the compiler conservatively associates results with compatible borrowed arguments.

```k run
import "std:fmt"

fun copy_first(xs: &list[string]) -> string {
    return xs[0].clone()
}

fun look_first(xs: &list[string]) -> &string {
    return xs[0]
}

fun main() {
    names: list[string] = {"Ada"}
    saved := copy_first(&names)
    borrowed := look_first(&names)
    fmt.println(borrowed)
    names.clear()
    fmt.println(saved)
}
```

A borrowed struct lets you read the element and its fields without copying. Use `.clone()` to keep a separate value.

```k run
struct Item {
    name: string
    score: int
}

fun item_at(items: &list[Item], i: int) -> &Item {
    return items[i]
}

fun main() {
    items: list[Item] = {{name: "Book", score: 7}}
    item := item_at(&items, 0)
    assert(item.name == "Book" && item.score == 7)
    saved := item.clone()
    items.clear() // the last use of item is over and saved owns its copy
    assert(saved.name == "Book" && saved.score == 7)
}
```

Do not invalidate the source while using the borrow. Read-only fields cannot be taken with `.take()` or passed through `*`.

**Expected compile error**

```k error
struct Item {
    name: string
}

fun item_at(items: &list[Item], i: int) -> &Item {
    return items[i]
}

fun main() {
    items: list[Item] = {{name: "Book"}}
    item := item_at(&items, 0)
    items.clear()
    assert(item.name == "Book")
}
```

Each result tracks its own source. An unused result leaves other borrows unaffected.

```k run
fun both(a: &string, b: &string) -> &string, &string {
    return a, b
}

fun main() {
    a: string = "first"
    b: string = "second"
    x, y := both(&a, &b)
    b.clear() // y is no longer used and x only depends on a
    assert(x == "first")
}
```

Calling `consume(value)` with an owned argument transfers ownership. The original variable cannot be used again until assigned a new value. This also applies to strings. Write `consume(value.clone())` to keep using the original.

```k run
fun prefix(text: &string) -> &string {
    return text[0..1]
}

fun split(text: &string) -> &string, string {
    return prefix(text), text.clone()
}

fun main() {
    source := "Ada".clone()
    part, independent := split(&source)
    alias := part
    assert(alias == "A")
    source.clear() // part and alias are no longer used
    assert(independent == "Ada")
}
```

### Moving, cloning and taking containers

Ordinary container assignment always moves the container. Later changes to individual entries cannot change this. Use `&` to read the same container through another name or `.clone()` for an independent copy.

```k run
import "std:fmt"

fun main() {
    a: list[int] = {1, 2}
    b := a
    b.push(3)
    fmt.println(b.len)
    c := b.clone()
    c.clear()
    fmt.println(b.len)
}
```

To extract part of an owner, write `items[i].take()`. It leaves an initial value in the slot. Use `.clone()` to make a copy. Ordinary assignment and `.take()` both copy values of copyable types. Cloning a borrow creates an owner. Cloning an owner recursively uses built-in operations without calling user functions.

Supply an argument to leave a specific replacement after taking a value.

```k run
fun main() {
    items: list[int] = {1, 2}
    old := items.take({9})
    assert(old.len == 2 && items.len == 1 && items[0] == 9)
    count := 3
    previous := count.take(7)
    assert(previous == 3 && count == 7)
}
```

For a resource with private fields, pass the result of a constructor, for instance `old := current.take(open_resource(...))`. The source receives a complete new value and no empty state is required. For a union, `u.take(Type, replacement)` extracts a matching payload and `u.take(replacement)` replaces the whole union.

### Reading and extracting elements

`get` returns an optional containing a copyable value or a borrowed string. For another owned type, use `if v := &get(...)` to read in place or `if v := *get(...)` to modify it. Extract the owner with `.take()` or `remove`. Optional access to a string field with `?.name` returns a view. Clone it to keep it across changes to the source.

```k run
import "std:fmt"

struct User {
    name: string
    age: int
}

fun main() {
    users: list[User] = {{name: "Ada", age: 10}}
    u := users[0].clone()
    name := (users.get(0)?.name or "").clone()
    users.clear()
    fmt.println("{u.name} {name}")
}
```

### Writing an iterator

Return `T?` and keep the position in a final `*State` parameter. The loop `for item in next(source)` creates the state and passes it as the last argument. For string slices, return `-> &string?`. The caller owns the original text and the state need only store an offset. Finish reading a word before modifying the string. The iterators `strings.each_line`, `each_field` and `each_split` follow this contract. Assignment keeps the borrow. Cloning produces an owned string.

### Resources and custom cleanup

Annotate a cleanup function with `@drop`. The resource now moves even if every field is a number, since an integer might hold a file descriptor. Each resource is released once. The function takes `*T` or `T`. Built-in cloning is unavailable. Provide an explicit function if the resource can be duplicated.

```k run
import "std:fmt"

struct Door {
    id: int
}

@drop fun close(d: *Door) {
    fmt.println(d.id)
}

fun main() {
    a := Door{id: 7}
    b := a
    fmt.println(b.id)
}
```

Cleanup runs for every created value, including `Door{}`, `Door{id: 0}` and an empty struct. Zero can represent a real resource. Moving leaves a single owner. An optional containing `none` has no resource to release.

To duplicate a list of resources, call your duplication function once per element.

```k run
drops: int = 0

struct Image {
    pixels: list[u8]
}

@drop fun close(value: *Image) {
    drops += 1
}

fun duplicate(value: &Image) -> Image {
    return Image{pixels: value.pixels.clone()}
}

fun duplicate_all(values: &list[Image]) -> list[Image] {
    result: list[Image]
    for value in &values {
        result.push(duplicate(value))
    }
    return result
}

fun exercise() {
    images: list[Image] = {{pixels: {1, 2}}, {pixels: {3, 4}}}
    copies := duplicate_all(&images)
    copies[0].pixels[0] = 9
    assert(images[0].pixels[0] == 1 && copies[0].pixels[0] == 9)
}

fun main() {
    exercise()
    assert(drops == 4)
}
```

Here `duplicate` borrows the original with `&` and returns a new owner. You can name the function `clone`, add parameters, make it generic or return an error. Use `pub` for external access, ordinary package visibility by default or `file` for one file. The compiler never inserts such a function automatically. There is no `@clone` annotation. The list `images` cannot use `.clone()` because its elements have `@drop`. The custom cleanup and the automatic cleanup of fields still run.

### Common questions

For a composite type to be copyable, every union variant, array element and optional payload must be copyable. Adding an owned string, container or resource makes a struct an owner. A read-only parameter remains read-only. To modify a local copy, first save it in a variable. To modify the caller's value, use `*T`.
