## Type methods

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#type-methods) · [All chapters](../../doc.md)

Dot syntax covers built-in operations such as `xs.push(x)`, `frame.reset()` and `m.remove(k)`. The call `button.on_click()` invokes a function stored in a field. A regular function such as `fun price(order: &Order) -> int` can be called with `price(&order)` or `order.price()`.

`xs.map(project)` builds a new list. The function receives each element in order and may return a different type. This operation is available without imports.

```k run
struct Order {
    price: int
}

fun price(order: &Order) -> int = order.price

fun main() {
    orders: list[Order] = {{price: 1200}, {price: 300}}
    prices := orders.map(price)
    assert(prices.len == 2 && prices[0] == 1200 && prices[1] == 300)
}
```

<details>
<summary><code>Any type · clone()</code></summary>

```k
import "std:fmt"

struct Hero {
    name: string
    bag: list[string]
}

fun main() {
    a := Hero{name: "Anna"}
    a.bag.push("potion")
    b := a.clone()              // deep copy of the string and list
    b.bag.push("sword")
    fmt.println("{a.bag.len} {b.bag.len}")
}
```

</details>

<details>
<summary><code>Any type · take()</code></summary>

```k
import "std:fmt"

fun main() {
    nums: list[int] = {1, 2, 3}
    mine := nums.take()         // take the list, leaving it empty
    fmt.println("{mine.len} {nums.len}")
    old := mine.take({9})       // return the old list and put a new one in mine
    fmt.println("{old.len} {mine.len} {mine[0]}")
    count := 3
    previous := count.take(7)   // a replacement works for copyable values too
    fmt.println("{previous} {count}")
}
```

</details>

<details>
<summary><code>string · len</code></summary>

```k
import "std:fmt"

fun main() {
    s := "лес"
    fmt.println("{s.len}")      // each Cyrillic letter here takes two bytes
}
```

</details>

<details>
<summary><code>string · push(x)</code></summary>

```k
import "std:fmt"

fun main() {
    s := "level".clone()
    s.push(" 2")
    s.push('!')
    fmt.println("{s}")
}
```

</details>

<details>
<summary><code>string · s[a..b]</code></summary>

```k
import "std:fmt"

fun main() {
    s := "Пуск игры"
    first := s[0..8]            // a zero-copy slice using byte offsets
    fmt.println("[{first}]")
}
```

</details>

<details>
<summary><code>list[T] · len</code></summary>

```k
import "std:fmt"

fun main() {
    nums: list[int] = {4, 5, 6}
    fmt.println("{nums.len}")
}
```

</details>

<details>
<summary><code>list[T] · get(i)</code></summary>

```k
import "std:fmt"

fun main() {
    hp: list[int] = {30, 10}
    a := hp.get(1) or 0
    b := hp.get(9) or -1        // fallback for a missing index
    fmt.println("{a} {b}")
}
```

</details>

<details>
<summary><code>list[T] · push(x)</code></summary>

```k
import "std:fmt"

fun main() {
    nums: list[int]
    nums.push(7)
    nums.push(8)
    fmt.println("{nums.len} {nums[1]}")
}
```

</details>

<details>
<summary><code>list[T] · pop()</code></summary>

```k
import "std:fmt"

fun main() {
    stack: list[int] = {1, 2}
    top := stack.pop() or -1
    fmt.println("{top} {stack.len}")
}
```

</details>

<details>
<summary><code>list[T] · clear()</code></summary>

```k
import "std:fmt"

fun main() {
    nums: list[int] = {1, 2, 3}
    nums.clear()
    fmt.println("{nums.len}")
}
```

</details>

<details>
<summary><code>list[T] · xs[a..b]</code></summary>

```k
import "std:fmt"

fun main() {
    nums: list[int] = {10, 20, 30, 40}
    mid := nums[1..3]           // borrow a slice without copying
    fmt.println("{mid.len} {mid[0]}")
}
```

</details>

<details>
<summary><code>map[K, V] · len</code></summary>

```k
import "std:fmt"

fun main() {
    ages: map[string, int]
    ages["Anna"] = 30
    ages["Boris"] = 25
    fmt.println("{ages.len}")
}
```

</details>

<details>
<summary><code>map[K, V] · get(k)</code></summary>

```k
import "std:fmt"

fun main() {
    prices: map[string, int]
    prices["sword"] = 120
    sword := prices.get("sword") or 0
    bow := prices.get("bow") or 0
    fmt.println("{sword} {bow}")
}
```

</details>

<details>
<summary><code>map[K, V] · has(k)</code></summary>

```k
import "std:fmt"

fun main() {
    prices: map[string, int]
    prices["sword"] = 120
    fmt.println("{prices.has("sword")} {prices.has("bow")}")
}
```

</details>

<details>
<summary><code>map[K, V] · m[k] = v</code></summary>

```k
import "std:fmt"

fun main() {
    counts: map[string, int]
    counts["forest"] = 1
    counts["forest"] += 1          // start at zero for a new key
    counts["river"] += 1
    fmt.println("{counts["forest"]} {counts["river"]}")
}
```

</details>

<details>
<summary><code>map[K, V] · remove(k)</code></summary>

```k
import "std:fmt"

fun main() {
    names: map[int, string]
    names[1] = "Anna"
    if n := names.remove(1) {     // return the value and remove the key
        fmt.println("{n} {names.len}")
    }
}
```

</details>

<details>
<summary><code>map[K, V] · clear()</code></summary>

```k
import "std:fmt"

fun main() {
    ages: map[string, int]
    ages["Anna"] = 30
    ages.clear()
    fmt.println("{ages.len}")
}
```

</details>

<details>
<summary><code>pool[T] · len</code></summary>

```k
import "std:fmt"

struct Enemy {
    hp: int
}

fun main() {
    enemies: pool[Enemy]
    _ = enemies.add(Enemy{hp: 10})
    b := enemies.add(Enemy{hp: 5})
    enemies.remove(b)
    fmt.println("{enemies.len}")    // live entries
}
```

</details>

<details>
<summary><code>pool[T] · add(x)</code></summary>

```k
import "std:fmt"

struct Enemy {
    name: string
}

fun main() {
    enemies: pool[Enemy]
    orc := enemies.add(Enemy{name: "orc"})   // the handle can be stored anywhere
    fmt.println("{enemies[orc].name}")
}
```

</details>

<details>
<summary><code>pool[T] · get(h)</code></summary>

```k
import "std:fmt"

struct Enemy {
    hp: int
}

fun main() {
    enemies: pool[Enemy]
    orc := enemies.add(Enemy{hp: 30})
    if e := *enemies.get(orc) {
        e.hp -= 10
    }
    fmt.println("{enemies[orc].hp}")
}
```

</details>

<details>
<summary><code>pool[T] · has(h)</code></summary>

```k
import "std:fmt"

struct Enemy {
    hp: int
}

fun main() {
    enemies: pool[Enemy]
    bat := enemies.add(Enemy{hp: 5})
    fmt.println("{enemies.has(bat)}")
    enemies.remove(bat)
    fmt.println("{enemies.has(bat)}")
}
```

</details>

<details>
<summary><code>pool[T] · remove(h)</code></summary>

```k
import "std:fmt"

struct Enemy {
    name: string
}

fun main() {
    enemies: pool[Enemy]
    orc := enemies.add(Enemy{name: "orc"})
    if e := enemies.remove(orc) {
        fmt.println("{e.name} {enemies.len}")
    }
}
```

</details>

<details>
<summary><code>pool[T] · clear()</code></summary>

```k
import "std:fmt"

fun main() {
    p: pool[int]
    _ = p.add(1)
    _ = p.add(2)
    p.clear()
    fmt.println("{p.len}")
}
```

</details>

<details>
<summary><code>set[E] · len</code></summary>

```k
import "std:fmt"

enum Button {
    Jump
    Run
}

fun main() {
    held: set[Button]
    held += Button.Jump
    fmt.println("{held.len}")
}
```

</details>

<details>
<summary><code>set[E] · has(x)</code></summary>

```k
import "std:fmt"

enum Button {
    Jump
    Run
}

fun main() {
    held: set[Button]
    held += Button.Run
    fmt.println("{held.has(Button.Run)} {held.has(Button.Jump)}")
}
```

</details>

<details>
<summary><code>set[E] · s += x</code></summary>

```k
import "std:fmt"

enum Button {
    Jump
    Run
}

fun main() {
    held: set[Button]
    held += Button.Jump
    held += Button.Run
    fmt.println("{held.len}")
}
```

</details>

<details>
<summary><code>set[E] · s -= x</code></summary>

```k
import "std:fmt"

enum Button {
    Jump
    Run
}

fun main() {
    held: set[Button] = {Button.Jump, Button.Run}
    held -= Button.Jump
    fmt.println("{held.len} {held.has(Button.Jump)}")
}
```

</details>

<details>
<summary><code>T[N] · len</code></summary>

```k
import "std:fmt"

fun main() {
    cells: bool[16]
    fmt.println("{cells.len}")
}
```

</details>

<details>
<summary><code>T[N] · a[i]</code></summary>

```k
import "std:fmt"

fun main() {
    a: int[4] = {1, 2, 3, 4}
    a[2] = 30
    fmt.println("{a[2]}")
}
```

</details>

<details>
<summary><code>chan[T] · send(x)</code></summary>

```k
import "std:fmt"

fun main() {
    ch := chan[int](2)
    ch.send(5)                  // wait if the channel is full
    fmt.println("{ch.recv() or 0}")
}
```

</details>

<details>
<summary><code>chan[T] · recv()</code></summary>

```k
import "std:fmt"

fun worker(out: &chan[int]) {
    out.send(42)
}

fun main() {
    out := chan[int](1)
    task worker(&out)
    fmt.println("{out.recv() or 0}")   // wait for a value
}
```

</details>

<details>
<summary><code>chan[T] · try_recv()</code></summary>

```k
import "std:fmt"

fun main() {
    ch := chan[int](1)
    a := ch.try_recv() or -1    // return none immediately if empty
    ch.send(7)
    b := ch.try_recv() or -1
    fmt.println("{a} {b}")
}
```

</details>

<details>
<summary><code>chan[T] · close()</code></summary>

```k
import "std:fmt"

fun main() {
    ch := chan[int](4)
    ch.send(1)
    ch.close()
    for n in &ch {               // until closed and drained
        fmt.println("{n}")
    }
}
```

</details>

<details>
<summary><code>task[T] · wait()</code></summary>

```k
import "std:fmt"

fun square(x: int) -> int {
    return x * x
}

fun main() {
    h := task square(7)
    fmt.println("{h.wait()}")
}
```

</details>

<details>
<summary><code>task[T] · ready()</code></summary>

```k
import "std:fmt"

fun square(x: int) -> int {
    return x * x
}

fun main() {
    h := task square(7)
    early := h.ready()          // poll without blocking the frame
    n := h.wait()               // wait and collect the result
    _ = early
    fmt.println("{n}")
}
```

</details>

<details>
<summary><code>thread[T] · wait()</code></summary>

```k
import "std:fmt"

fun sum(n: int) -> int {
    t := 0
    for i in 0..n {
        t += i
    }
    return t
}

fun main() {
    t := thread sum(100)
    fmt.println("{t.wait()}")
}
```

</details>

<details>
<summary><code>atomic[T] · load()</code></summary>

```k
import "std:fmt"

fun main() {
    hits := atomic[int](3)
    fmt.println("{hits.load()}")
}
```

</details>

<details>
<summary><code>atomic[T] · store(x)</code></summary>

```k
import "std:fmt"

fun main() {
    hits := atomic[int](0)
    hits.store(10)
    fmt.println("{hits.load()}")
}
```

</details>

<details>
<summary><code>atomic[T] · add(n)</code></summary>

```k
import "std:fmt"

fun main() {
    hits := atomic[int](5)
    now := hits.add(2)          // new value
    fmt.println("{now} {hits.load()}")
}
```

</details>

<details>
<summary><code>atomic[T] · swap(x)</code></summary>

```k
import "std:fmt"

fun main() {
    hits := atomic[int](5)
    old := hits.swap(9)
    fmt.println("{old} {hits.load()}")
}
```

</details>

<details>
<summary><code>atomic[T] · compare_swap(a, b)</code></summary>

```k
import "std:fmt"

fun main() {
    hits := atomic[int](5)
    ok := hits.compare_swap(5, 6)    // change 5 to 6
    no := hits.compare_swap(5, 7)    // no change because the value is no longer 5
    fmt.println("{ok} {no} {hits.load()}")
}
```

</details>

<details>
<summary><code>arena · used()</code></summary>

```k
import "std:fmt"

fun main() {
    level: arena
    tiles: list[int] in level
    for i in 0..100 {
        tiles.push(i)
    }
    fmt.println("{level.used() > 0}")
}
```

</details>

<details>
<summary><code>arena · reserved()</code></summary>

```k
import "std:fmt"

fun main() {
    level: arena
    level.reserve(65536)
    fps := 120
    text: string in level = "FPS: {fps}"
    assert(text == "FPS: 120")
    fmt.println("{level.reserved() >= 65536}")
}
```

</details>

<details>
<summary><code>arena · peak()</code></summary>

```k
import "std:fmt"

fun main() {
    level: arena
    level.reserve(65536)
    fps := 120
    text: string in level = "FPS: {fps}"
    assert(text == "FPS: 120")
    fmt.println("{level.peak() > 0}")
}
```

</details>

<details>
<summary><code>arena · growths()</code></summary>

```k
import "std:fmt"

fun main() {
    level: arena
    level.reserve(65536)
    fps := 120
    text: string in level = "FPS: {fps}"
    assert(text == "FPS: 120")
    fmt.println("{level.growths() > 0}")
}
```

</details>

<details>
<summary><code>arena · reserve(bytes)</code></summary>

```k
import "std:fmt"

fun main() {
    level: arena
    level.reserve(65536)
    fps := 120
    text: string in level = "FPS: {fps}"
    assert(text == "FPS: 120")
    fmt.println("{level.reserved() >= 65536}")
}
```

</details>

<details>
<summary><code>arena · reset()</code></summary>

```k
import "std:fmt"

fun main() {
    level: arena
    tiles: list[int] in level
    tiles.push(1)
    level.reset()                // release everything and empty tiles
    fmt.println("{tiles.len}")
}
```

</details>

<details>
<summary><code>T? · x or y</code></summary>

```k
import "std:fmt"

fun main() {
    o: int? = none
    v := o or 5
    fmt.println("{v}")
}
```

</details>

<details>
<summary><code>T? · if v := x</code></summary>

```k
import "std:fmt"

fun main() {
    o: int? = 3
    if v := o {
        fmt.println("found {v}")
    } else {
        fmt.println("missing")
    }
}
```

</details>

<details>
<summary><code>box[T], shared[T] · inner methods</code></summary>

```k
import "std:fmt"

struct Node {
    v: int
}

fun main() {
    b := box(Node{v: 6})
    b.v += 1                    // access fields of the contained value
    fmt.println("{b.v}")
}
```

</details>

<details>
<summary><code>box[T], shared[T] · clone() on shared</code></summary>

```k
import "std:fmt"

struct Level {
    name: string
}

fun main() {
    lv := shared[Level](Level{name: "workshop"})
    other := lv.clone()         // share the data without copying it
    fmt.println("{other.name}")
}
```

</details>

<details>
<summary><code>map[K, V] · reserve(n)</code></summary>

```k
import "std:fmt"

fun main() {
    cells: map[ivec2, int]
    cells.reserve(1000)
    cells[ivec2{2, 3}] = 7
    fmt.println("{cells.len} {cells[ivec2{2, 3}]}")
}
```

</details>

<details>
<summary><code>T or E · r or fallback</code></summary>

```k
import "std:fmt"

fun divide(a: int, b: int) -> int or string {
    if b == 0 {
        return fail "division by zero"
    }
    return ok a / b
}

fun main() {
    n := divide(10, 0) or -1
    fmt.println(n)
}
```

</details>

<details>
<summary><code>T or E · switch r</code></summary>

```k
import "std:fmt"

fun read_count() -> int or string {
    return fail "data unavailable"
}

fun main() {
    pending := read_count()
    switch result_value in pending {
    case ok:
        n := result_value
        fmt.println(n)
    case fail:
        reason := result_value
        fmt.println(reason)
    }
}
```

</details>

<details>
<summary><code>T or E · r?</code></summary>

```k
import "std:fmt"

fun read_count() -> int or string {
    return ok 42
}

fun main() -> void or string {
    n := read_count()?
    fmt.println(n)
    return ok
}
```

</details>

Built-in `.clone()` works for types that support ordinary cloning. Use `.take()` to extract a value from a mutable variable, field or element. For a copyable type both operations leave the original unchanged. Cloning a borrow creates an owner. Cloning an owner copies the contained values recursively. The compiler checks support when specializing a generic. Arenas, threads and values containing `@drop` or `@resource` resources cannot be cloned this way.

For special duplication, call a function such as `duplicate(value)` or `clone(value)` explicitly. A function named `clone` follows ordinary visibility, overload, generic and error rules. It does not override `.clone()`. There is no `@clone` annotation. For C resources you might call `dup` or increment a reference count.

For `shared` values, channels, mutexes and atomics, cloning creates another handle to the same state.

Taking an owned value leaves its initial state behind. The current package must be allowed to construct that state. An ordinary move skips initialization and constructors. Use `.take(replacement)` to store a specific new value and return the old one. The replacement is evaluated first and follows ordinary ownership rules. For copyable values, `.take()` copies and `.take(replacement)` also replaces the source.

### Methods by type

#### string: len, push, clear, reserve, clone, take
```k run
import "std:fmt"

fun main() {
    s := "rain".clone()
    s.push("bow")
    copy := s.clone()
    copy.push('!')
    taken := s.take()                  // s is now empty
    fmt.println("{taken} {copy} {copy.len} [{s}]")
}
```

#### string · Reusing a text buffer
`reserve(n)` makes room for n bytes without changing the text. `clear()` removes the text but retains the buffer. Subsequent appends reuse the allocation while the text fits. These operations require a mutable string owner. Finish using borrowed text before calling them. Repeated growth is geometric, so capacity may exceed n. The compiler evaluates the capacity expression before locating the target. If that expression mutates the containing list, the element access is checked again.

```k run
import "std:fmt"

fun main() {
    title: string
    title.reserve(64)
    for fps in 118..121 {
        title.clear()
        title.push("FPS: {fps}")
        fmt.println(title)
    }
}
```

#### list: push, pop, get, remove, swap_remove, clear, clone, take
```k run
import "std:fmt"

fun main() {
    nums: list[int] = {1, 2}
    nums.push(3)
    last := nums.pop() or 0
    second := nums.get(1) or -1
    copy := nums.clone()
    first := copy.remove(0)
    nums.clear()
    fmt.println("{last} {second} {first} {copy.len} {nums.len}")
}
```

#### map: get, has, remove, clear, take()
```k run
import "std:fmt"

fun main() {
    ages: map[string, int]
    ages["Anna"] = 30
    ages["Boris"] = 25
    a := ages.get("Anna") or 0
    known := ages.has("Vera")
    ages.remove("Boris")
    if b := ages.remove("Anna") {  // the key is gone
        fmt.println("removed {b}")
    }
    fmt.println("{a} {known} {ages.len}")
}
```

#### set: += -= in, len
```k run
import "std:fmt"

enum Button {
    Jump
    Run
    Fire
}

fun main() {
    held: set[Button]
    held += Button.Jump
    held += Button.Fire
    held -= Button.Jump
    fmt.println("{held.len} {held.has(Button.Fire)} {held.has(Button.Jump)}")
}
```

#### pool: add, get, has, remove, take()
```k run
import "std:fmt"

struct Enemy {
    name: string
    hp: int
}

fun main() {
    enemies: pool[Enemy]
    orc := enemies.add(Enemy{name: "orc", hp: 30})
    bat := enemies.add(Enemy{name: "bat", hp: 5})
    if e := *enemies.get(orc) {
        e.hp -= 10
    }
    enemies.remove(bat)
    fmt.println("{enemies.has(bat)} {enemies.len}")
    if e := enemies.remove(orc) {
        fmt.println("{e.name}: {e.hp}")
    }
}
```

#### Structs · Deep copies and taking ownership
```k run
import "std:fmt"

struct Level {
    name: string
    enemies: list[int]
}

fun main() {
    l := Level{name: "forest"}
    l.enemies.push(5)
    backup := l.clone()                // also copy the nested data
    old := l.take()                    // l now holds the zero value
    fmt.println("{backup.name} {old.enemies.len} [{l.name}] {l.enemies.len}")
}
```

#### chan: send, recv, try_recv, close
```k run
import "std:fmt"

fun main() {
    ch := chan[int](4)
    ch.send(1)
    ch.send(2)
    ch.close()
    a := ch.recv() or 0
    b := ch.try_recv() or 0
    c := ch.recv() or -1               // a closed and empty channel returns none
    fmt.println("{a} {b} {c}")
}
```

#### Tasks and threads · wait and ready
```k run
import "std:fmt"

fun square(x: int) -> int {
    return x * x
}

fun main() {
    h := task square(7)
    t := thread square(3)
    fmt.println("{h.wait()} {t.wait()}")
}
```

#### atomic: load, store, add, swap, compare_swap
```k run
import "std:fmt"

fun main() {
    count := atomic[int](0)
    old := count.add(5)
    count.store(10)
    prev := count.swap(20)
    ok := count.compare_swap(20, 21)
    fmt.println("{old} {prev} {ok} {count.load()}")
}
```

#### Arenas · used and reset, with an ordinary string for an error
```k run
import "std:fmt"

fun main() {
    level: arena
    tiles: list[int] in level
    for i in 0..100 {
        tiles.push(i)
    }
    fmt.println("in use: {level.used() > 0}")
    level.reset()                       // release everything together, leaving tiles empty
    e := "file not found"
    fmt.println("{tiles.len} {e}")
}
```
