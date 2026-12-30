## Collections

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#collections) · [All chapters](../../doc.md)

### list

An untyped positional literal takes its element type from the first expression. For example, `xs := {1 + 1, 1}` produces a `list[int]`.

```k run
import "std:fmt"

fun main() {
    nums: list[int]                    // empty, no allocation
    nums.push(3)
    nums.push(1)
    nums.push(2)
    ys: list[int] = {10, 20, 30}     // initialize the elements with one allocation
    last := nums.pop() or 0            // pop returns int? and yields none for an empty list
    fmt.println("{nums.len} {nums[0]} {last} {ys[2]}")
    zs := ys.clone()                 // explicit copy
    mid := zs.remove(1)              // remove and shift the remaining elements
    first := zs.swap_remove(0)       // replace with the last element
    ys.clear()
    fmt.println("{ys.len} {zs.len} {mid} {first}")
}
```

`xs.reserve(n)` makes room for at least n elements without changing the length or existing values. Read the current capacity with `xs.cap`. Calling `clear()` retains capacity. This applies to ordinary lists, arena lists and `soa list`. A borrowed slice cannot grow.

```k run
import "std:fmt"

fun main() {
    xs: list[int]
    xs.reserve(100)
    for i in 0..100 {
        xs.push(i)
    }
    assert(xs.cap >= 100 && xs.len == 100)
    xs.clear()
    fmt.println(xs.len)
}
```

Like `pop`, `remove(i)` and `swap_remove(i)` transfer a whole element without copying. Use `remove` to preserve order, for example in chat history. It shifts elements in O(n) time. Use `swap_remove` for particles or bullets where order is unimportant. It replaces the element with the last one in constant time. For stable entity references, use `pool` and `handle`.

Calling `xs.remove(i)`, `xs.swap_remove(i)` or `xs.pop()` as a statement discards and releases the removed element. The indexed operations panic for an invalid index. A call to `pop()` returns `T?` and yields `none` for an empty list.

For lists and arrays, `==` and `!=` compare length and contents in order, ignoring addresses and capacity. The comparison stops at the first difference and allocates no memory. Nested lists, strings, optionals and structs with comparable fields work. Resources, maps and pools do not support this comparison.

```k run
import "std:fmt"

fun main() {
    a: list[string] = {"one", "two"}
    b := a.clone()
    fmt.println(a == b)
    b[1] = "three"
    fmt.println(a != b)
}
```

Out-of-bounds indexing causes a panic. The compiler removes checks where it can prove that the index is valid.

**Expected runtime panic**

```k panic
import "std:fmt"

fun main() {
    nums: list[int] = {1}
    i := 3
    fmt.println("{nums[i]}")
}
```

### Slices

`nums[a..b]` borrows elements without copying. You can also write `nums[a..]`, `nums[..b]` and `nums[a..=b]`. Read the slice, slice it further or pass it to a read parameter. Use `.clone()` to own a new list. A function returning `-> &list[int]` can borrow a slice from a parameter with `return xs[1..xs.len - 1]`, just like a string slice.

```k run
import "std:fmt"

fun sum(nums: &list[int]) -> int {
    t := 0
    for x in &nums {
        t += x
    }
    return t
}

fun main() {
    nums: list[int] = {1, 2, 3, 4, 5}
    mid := nums[1..4]
    fmt.println("{mid.len} {mid[0]} {sum(mid)} {sum(nums[3..])}")
    own_copy := mid.clone()
    fmt.println("{own_copy.len}")
}
```

Keep the original list unchanged while using the slice. A `push` could move its data.

**Expected compile error**

```k error
import "std:fmt"

fun main() {
    nums: list[int] = {1, 2, 3}
    part := nums[1..]
    nums.push(4)
    fmt.println("{part[0]}")
}
```

Use `*nums[a..b]` to mutate part of the list. For example, `sort.asc(*nums[2..5])` sorts that range in place. A function taking `xs: *list[T]` may accept the slice if its calls cannot change the length or replace `xs`. The compiler checks this transitively and points to forbidden operations such as `push`, `pop`, `remove` and `clear`. Two mutable slices in one call need provably disjoint bounds. Examples include `*nums[0..2], *nums[2..4]` and `*nums[..h], *nums[h..]`.

```k run
import "std:fmt"
import "std:sort"

fun fill(xs: *list[int], v: int) {
    for x in *xs {
        x = v
    }
}

fun main() {
    nums: list[int] = {9, 8, 7, 6, 5, 4}
    sort.asc(*nums[2..5])                        // 9 8 5 6 7 4
    fill(*nums[..2], 0)                          // 0 0 5 6 7 4
    fmt.println("{nums[0]} {nums[2]} {nums[4]}")
}
```

```k run
import "std:fmt"

fun swap_parts(a: *list[int], b: *list[int]) {
    for i in 0..a.len {
        t := a[i]
        a[i] = b[i]
        b[i] = t
    }
}

fun main() {
    nums: list[int] = {1, 2, 3, 4, 5, 6}
    h := nums.len / 2
    swap_parts(*nums[..h], *nums[h..])           // 4 5 6 1 2 3
    fmt.println("{nums[0]} {nums[3]}")
}
```

**Expected compile error**

```k error
fun grow(xs: *list[int]) {
    xs.push(1)
}

fun main() {
    nums: list[int] = {1, 2, 3}
    grow(*nums[1..])        // grow changes the length, which a slice cannot do
}
```

### Fixed arrays

Arrays live inline on the stack or inside a struct. A `T[N][M]` grid is contiguous. The length is a constant integer from `1` to `2147483647`. Larger sizes are rejected. Both `.len` and `len(a)` evaluate the source once, even with a known size. For instance, `make_array().len` calls `make_array()`.

```k run
import "std:fmt"

fun main() {
    a: int[4] = {1, 2, 3, 4}
    a[2] = 30
    grid: int[3][4]                  // 3 rows of 4
    grid[1][2] = 7
    total := 0
    for x in &a {
        total += x
    }
    fmt.println("{a.len} {total} {grid[1][2]} {grid.len} {grid[0].len}")
}
```

### map

`m.reserve(n)` prepares space for n entries without changing `len` or adding keys. The tables survive `clear()`. With numeric keys and plain values this can avoid allocations during a frame. Owned strings and lists still need their own storage. Reserving can move entries and compact deleted slots, so finish using any borrowed values first.

```k run
import "std:fmt"

fun main() {
    cells: map[ivec2, int]
    cells.reserve(1000)
    for frame in 0..3 {
        cells.clear()
        for x in 0..100 {
            cells[ivec2{i32(x), i32(frame)}] = x
        }
    }
    fmt.println("{cells.len}")
}
```

```k run
import "std:fmt"

fun main() {
    counts: map[string, int]
    words: list[string] = {"forest", "river", "forest"}
    for w in &words { // absent keys start at zero for +=
        counts[w] += 1
    }
    counts["hill"] = 5
    fmt.println("{counts["forest"]} {counts.has("sea")} {counts.len}")
    x := counts.get("sea") or -1         // a copy or none
    counts.remove("river")
    for k, v in &counts { // removal can change iteration order
        fmt.print("{k}={v} ")
    }
    fmt.println("{x}")
}
```

Keys can be numbers, enums, booleans, strings, handles, vectors or combinations of these in structs, arrays, optionals and unions. A `map[ivec2, Chunk]` works for a grid. Lists are comparable but cannot be keys. Borrowed views, pointers, containers and resources are also excluded. Hashing uses active fields and ignores padding. Equal keys, including +0 and -0, have the same hash. Inserting a key copies its strings.

```k run
struct Key {
    name: string
    region: int
}

fun main() {
    scores: map[Key, int]
    key := Key{name: "Alex", region: 1}
    scores[key] = 10
    key.name = "another name"
    assert(scores[Key{name: "Alex", region: 1}] == 10)
    assert(!scores.has(key))
}
```

Inserting a copyable key uses ordinary assignment. A map's `.clone()` duplicates keys and values with built-in cloning. A custom function named `clone` runs only when called explicitly.

```k run
copies: int = 0

struct Key {
    id: int
}

fun clone(value: &Key) -> Key {
    copies += 1
    return Key{id: value.id}
}

fun main() {
    key := Key{id: 7}
    same := key
    scores: map[Key, int]
    scores[same] = 10
    assert(copies == 0)
    duplicate := scores.clone()
    assert(copies == 0 && duplicate[key] == 10)
    copied_key := clone(key)
    assert(copies == 1 && copied_key.id == 7)
}
```

Reading `m[k]` panics if the key is absent. Use `m.get(k)` for `V?` or `m.has(k)` to test membership. Write `if v := m.get(k)` to inspect one value. The compiler rejects `for v in m.get(k)` because the call never advances.

Mutation through `m[k]` creates a missing entry with the initial value of `V`. This includes `m[k].push(x)`, `m[k].field = v`, `f(*m[k])` and `m[a][b].push(x)`. For an enum the initial value may be the first declared variant. The current package must be able to construct the value, so private constructors remain protected. Insert a ready value with `m[k] = create_value()`. Reads never create entries. Insertion is forbidden during iteration or while an element remains borrowed.

```k run
import "std:fmt"

struct Cell {
    x: int
    y: int
}

fun main() {
    chunks: map[ivec2, string]
    chunks[ivec2{1, 2}] = "forest"
    seen: map[Cell, int]
    seen[Cell{x: 1, y: 2}] += 1
    a := Cell{x: 1, y: 2}
    fmt.println("{chunks[ivec2{1, 2}]} {seen[a]} {a == Cell{x: 1, y: 2}}")
}
```

### Structure of arrays

A `soa list[T]` stores each field in its own array. All `life` values are contiguous, as are all `pos` values. A loop reading one field loads only that field's data. This can improve cache use and vectorization. Measure your actual access pattern.

```k run
import "std:fmt"

struct Particle {
    pos: vec2
    vel: vec2
    life: f32
}

struct World {
    particles: soa list[Particle]      // the field declaration uses the same syntax
}

fun step(w: *World, dt: f32) {
    for p in *w.particles {            // p.vel and p.pos access their respective arrays
        p.vel.y -= 9.8 * dt
        p.pos += p.vel * dt
        p.life -= dt
    }
}

fun main() {
    w: World
    for i in 0..4 {
        w.particles.push({pos: {f32(i), 0}, vel: {1, 3}, life: f32(i)})
    }
    step(*w, 0.5)
    w.particles[0].life = 10           // write directly into the field array
    gone := w.particles.swap_remove(1)
    fmt.println("{w.particles.len} {w.particles[0].pos.y:.2} {gone.life}")
}
```

- The usual list operations work, including `push`, `pop`, `remove`, `swap_remove`, `clear`, `get`, `len`, `clone`, `take`, indexing, iteration and JSON.
- A whole element has no single address. You cannot pass `*ps[i]`, borrow with `if v := *ps.get(i)` or use `ps[a..b]`. Update individual fields or pass the list and an index.
- Fields must have no owned memory. Numbers, booleans, vectors, enums and arrays work. Use an ordinary list for structs containing strings or lists.

### Blocked field arrays

`aosoa[16] list[T]` groups elements into blocks of 16, with a separate array for each field inside a block. Choose a constant power of two between 1 and 1024. Compare the layout with ordinary lists and `soa list` on your workload.

```k run
import "std:fmt"

struct Particle {
    x, velocity: f32
}

fun main() {
    particles: aosoa[16] list[Particle]
    particles.reserve(100)
    particles.push({x: 1, velocity: 2})
    for p in *particles {
        p.x += p.velocity * 0.5
    }
    fmt.println("{particles[0].x}")
}
```

Indexing, `push`, `reserve`, `remove`, `clone`, JSON and `for` work as usual. Fields, element addresses and slices have the same restrictions as a `soa list`. Capacity rounds up to whole blocks.

### Pools and handles

Use pools for game entities such as enemies, bullets and particles. A `handle[T]` encodes a slot and a generation. An old handle cannot find a deleted item even after another item takes its slot.

```k run
import "std:fmt"

struct Enemy {
    hp: int
}

fun main() {
    enemies: pool[Enemy]
    a := enemies.add({hp: 10})
    b := enemies.add({hp: 20})
    if e := *enemies.get(a) { // e refers to the element itself
        e.hp -= 3
    }
    enemies[b].hp += 1
    enemies.remove(a)
    c := enemies.add({hp: 99})              // reuse the slot previously held by a
    fmt.println("{enemies.has(a)} {enemies.has(c)} {enemies.len}")
    for h, e in *enemies {
        fmt.print("{e.hp} ")
    }
    fmt.println("")
}
```

**Expected runtime panic**

```k panic
struct Enemy {
    hp: int
}

fun main() {
    p: pool[Enemy]
    h := p.add({hp: 1})
    p.remove(h)
    p[h].hp = 5
}
```

During `for h, e in *p`, remove the **current** element with `p.remove(h)`. Its neighbors stay in place. After removing it, avoid reading or writing `e`. A common next step is `continue`. You cannot insert, clear the pool, remove another handle or remove an item during a second nested traversal of the same pool.

```k run
import "std:fmt"

struct Enemy {
    hp: int
}

fun main() {
    p: pool[Enemy]
    p.add({hp: 0})
    p.add({hp: 10})
    for h, e in *p {
        if e.hp <= 0 {
            p.remove(h)
            continue
        }
        e.hp -= 1
    }
    fmt.println(p.len)
}
```

### box

`box[T]` stores a value separately with one owner. Use it in recursive structures such as expression trees and scene graphs.

```k run
import "std:fmt"

struct Num {
    v: int
}

struct Bin {
    op: u8
    lhs: box[Expr]
    rhs: box[Expr]
}

union Expr {
    Num
    Bin
}

fun eval(e: &Expr) -> int {
    switch v in e {
    case Num:
        return v.v
    case Bin:
        a := eval(v.lhs)
        b := eval(v.rhs)
        return v.op == '+' ? a + b : a * b
    }
}

fun main() {
    e: Expr = Bin{op: '*', lhs: box(Num{v: 6}), rhs: box(Bin{op: '+', lhs: box(Num{v: 3}), rhs: box(Num{v: 4})})}
    fmt.println("{eval(&e)}")
}
```

### Collections in practice

#### Use indexing for a known element and get when the element might be absent
**Expected runtime panic**

```k panic
import "std:fmt"

fun main() {
    hp: list[int] = {30, 10}
    i := 5
    fmt.println("{hp[i]}")
}
```
```k run
import "std:fmt"

fun main() {
    hp: list[int] = {30, 10}
    i := 5
    x := hp.get(i) or 0
    if v := hp.get(1) {
        fmt.println("second: {v}")
    }
    fmt.println("{x}")
}
```

#### Use get or has for a missing key. A counter can start with +=.
**Expected runtime panic**

```k panic
import "std:fmt"

fun main() {
    prices: map[string, int]
    prices["sword"] = 120
    fmt.println("{prices["bow"]}")
}
```
```k run
import "std:fmt"

fun main() {
    prices: map[string, int]
    prices["sword"] = 120
    bow := prices.get("bow") or 0
    if prices.has("sword") {
        fmt.println("sword available")
    }
    sold: map[string, int]
    sold["bow"] += 1
    fmt.println("{bow} {sold["bow"]}")
}
```

#### Use get for a copyable value or a borrowed string. Borrow owned elements explicitly.
**Expected compile error**

```k error
fun main() {
    groups: list[list[int]] = {{1, 2}}
    first := groups.get(0) or {}
}
```
```k run
import "std:fmt"

fun main() {
    names: list[string] = {"fox", "wolf"}
    first := names.get(0) or "nobody"            // borrow the string
    if n := names.get(1) {
        fmt.println("{first}, second: {n}")
    }
    mine := names[1].clone()
    mine.push("es")
    fmt.println("{mine} {names[1]}")
}
```

#### Modify an element with if v := *...get(...)
**Expected compile error**

```k error
fun main() {
    stock: map[string, list[int]]
    stock["bow"] = {1, 2}
    if s := &stock.get("bow") {
        s.push(3)
    }
}
```
```k run
import "std:fmt"

fun main() {
    stock: map[string, list[int]]
    stock["bow"] = {1, 2}
    if s := *stock.get("bow") {
        s.push(3)
    }
    fmt.println("{stock["bow"].len}")
}
```

#### Finish using a borrowed element before changing the container
```k run
import "std:fmt"

fun main() {
    names: list[string] = {"fox"}
    if n := (names.get(0)).clone() {
        names.push("hedgehog")
        fmt.println(n)
    }
}
```
```k run
import "std:fmt"

fun main() {
    names: list[string] = {"fox"}
    found := false
    if n := names.get(0) {
        found = n == "fox"
    }
    if found {
        names.push("hedgehog")
    }
    fmt.println("{names.len}")
}
```
