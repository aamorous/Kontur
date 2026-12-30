## Arenas

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#arenas) · [All chapters](../../doc.md)

An arena groups the storage for a level, document or frame. It allocates string bytes and list buffers in blocks. Call `reset()` to begin a fresh batch and reuse the blocks. After warming up a stable workload this can eliminate repeated allocations. Leaving the arena's lifetime releases its memory.

```k run
import "std:fmt"

struct Enemy {
    name: string
    hp: int
}

struct Level {
    mem: arena
    tiles: list[int] in mem              // elements live in mem
    enemies: list[Enemy] in mem
    title: string                           // ordinary heap storage
}

fun spawn(es: *list[Enemy]) {
    es.push({name: "orc", hp: 10})  // grows inside the arena
}

fun load(n: int) -> Level {
    l: Level = {title: "forest"}
    for i in 0..n {
        l.tiles.push(i)
    }
    spawn(*l.enemies)
    return l                             // return the level together with its arena
}

fun main() {
    l := load(1000)
    fmt.println("{l.title}: {l.tiles.len} tiles, {l.enemies[0].name}, {l.mem.used()} bytes used")

    frame: arena                         // per-frame storage
    for k in 0..3 {
        visible: list[int] in frame
        for i in 0..100 {
            visible.push(i * k)
        }
        fmt.println("frame {k}: {visible.len}, {frame.used()} bytes")
        frame.reset()                     // visible becomes empty
    }
}                                        // release l and frame
```

- **`a: arena`** declares an arena as a local or field. Its containing scope or struct owns it. Blocks are at least 64 KiB.
- **`nums: list[T] in a`** starts empty. The arena belongs to the same function or an earlier field of the same struct. The list keeps growing in that arena, including through a `*nums` argument to another function.
- **`a.reset()`** empties associated lists and keeps allocated blocks for reuse. Use **`a.used()`** to read the occupied byte count.
- **The arena stores the elements.** Owned strings and nested lists inside those elements can have their own heap storage, which is released normally.
- Both `nums.clone()` and `nums.take()` for an arena list produce a heap copy that can outlive the arena.

The compiler rejects an arena value that would outlive its storage.

**Expected compile error**

```k error
fun items() -> list[int] {
    level: arena
    nums: list[int] in level
    nums.push(1)
    return nums
}

fun main() {
    _ = items()
}
```

**Expected compile error**

```k error
import "std:fmt"

fun main() {
    level: arena
    nums: list[int] in level
    nums.push(1)
    for x in &nums {
        level.reset()
    }
}
```

| Invalid operation | Reason |
|---|---|
| `ys := nums`, `return nums` or `f(nums)` by value | The list depends on its arena. Use `nums.clone()` for an independent copy. |
| `nums = {...}` or `Level{tiles: ...}` | The arena list starts empty and stays in place. Use `clear` and `push`. |
| `a = b` | Objects backed by `a` would lose their storage. |
| `other := level` with live dependent lists | Those lists depend on the lifetime of their containing value. |
| `a.reset()` on an `*arena` parameter | Only the owner can reset the arena. The caller might still have live lists. |
| An arena field declared below its list | The arena must outlive its contents. |

### Strings in an explicit arena

In `title: string in frame = source` the declaration tells you where the bytes live. Interpolation builds directly into `frame` and ordinary strings are copied there. A local string can use a local arena or a `*arena` parameter. A string field uses an earlier arena field in the same struct.

Start each frame with `frame.reset()`. Here `draw_text` consumes the string immediately. If your draw queue keeps strings until submission, wait until it has consumed them before resetting their arena.

```k run
import "std:fmt"

fun draw_text(text: &string) {
    fmt.println(text)
}

fun main() {
    frame: arena
    for tick in 0..3 {
        frame.reset()
        fps := 120 + tick
        title: string in frame = "FPS: {fps}"
        draw_text(title)
    }
}
```

A helper can borrow an arena. Allocating preserves earlier strings. A function returning `-> &string` may return a view tied to the caller's arena. The compiler tracks that lifetime. The owner remains responsible for resetting the arena.

```k run
import "std:fmt"

fun caption(memory: *arena, fps: int) -> &string {
    text: string in memory = "FPS: {fps}"
    return text
}

fun hud_caption(memory: *arena, fps: int) -> &string {
    return caption(*memory, fps)       // the returned view depends on the same arena
}

fun main() {
    frame: arena
    first := hud_caption(*frame, 120)
    second := hud_caption(*frame, 121)
    fmt.println("{first}; {second}")
}
```

Two arenas are independent. Lists and strings can share a single arena's blocks.

```k run
import "std:fmt"

fun main() {
    frame: arena
    scratch: arena
    heading: string in frame = "Objects"
    visible: list[int] in frame
    for n in 0..3 {
        scratch.reset()
        line: string in scratch = "Object {n}"
        visible.push(n)
        fmt.println(line)
    }
    fmt.println("{heading}: {visible.len}")
    frame.reset()
    fmt.println("length after reset: {visible.len}")
}
```

Reassigning a string allocates new bytes in the same arena. Its old bytes remain until reset. After a reset you may assign new text, but the earlier value is unavailable.

```k run
import "std:fmt"

fun main() {
    frame: arena
    title: string in frame
    for n in 0..3 {
        frame.reset()
        title = "Frame {n}"
        fmt.println(title)
    }
}
```

Call `.clone()` for a string that can outlive an arena, including return values, fields and container elements. Use `&` for borrowed access.

```k run
import "std:fmt"
import "std:temp"

fun main() {
    frame: arena
    title: string in frame = "Saved message"
    saved: list[string]
    saved.push(title.clone())
    temp.reset()                    // title uses different storage and remains valid
    fmt.println(title)
    frame.reset()
    fmt.println(saved[0])
}
```

The compiler tracks resets across slices, helper results and callback calls. It rejects uses after reset.

**Expected compile error**

```k error
fun main() {
    frame: arena
    title: string in frame = "FPS: 120"
    frame.reset()
    assert(title.len > 0)
}
```

**Expected compile error**

```k error
fun caption(memory: *arena) -> &string {
    text: string in memory = "FPS: 120"
    return text
}

fun main() {
    frame: arena
    title := caption(*frame)
    frame.reset()
    assert(title.len > 0)
}
```

A `counts: map[string, int] in frame` puts the entries and index in the arena. Calling `frame.reset()` clears the map. Reserve a large address range with `frame.reserve_virtual(bytes)` and check the boolean result. After a reset, `frame.trim()` can return unused pages to the OS while retaining the address range.

Use `arena.reset()` in place of the removed `arena.free()`. It empties lists, invalidates borrowed string views and retains allocated blocks. A `list[string] in frame` places the element array in the arena while owned strings still have separate buffers.

### String fields and frame memory

A struct owns its arena and the associated strings. Return it from a function or move it into a list or map. Cloning creates independent storage. Both `title := &labels.title` and `saved := labels.title` retain a view tied to the owner. Use `saved := labels.title.clone()` for an independent string. An ordinary `string` field still holds its own value.

```k run
import "std:fmt"

struct Labels {
    memory: arena
    title: string in memory
    subtitle: string in memory
    values: list[int] in memory
}

fun fill(labels: *Labels, fps: int) {
    labels.title = "FPS: {fps}"
    labels.subtitle = "Prepared"
    labels.values.push(fps)
}

fun main() {
    labels: Labels = {title: "Ready"}
    labels.memory.reserve(65536)
    for fps in 120..123 {
        labels.memory.reset()
        fill(*labels, fps)
        fmt.println("{labels.title}: {labels.values[0]}")
    }
    copy := labels.clone()
    saved := labels.title.clone()
    labels.memory.reset()
    assert(labels.title == "" && labels.subtitle == "" && labels.values.len == 0)
    assert(copy.title == "FPS: 122" && saved == "FPS: 122")
}
```

Resetting the arena clears its string fields and dependent lists. Assigning `labels.title = "..."` allocates new bytes without disturbing earlier bytes until reset. Pass `*Labels` to a mutating helper. Passing `*labels.title` alone would lose the arena association and is rejected. Read arena strings as views and replace them to change the text. In a `list[string]` the element array and the bytes of each string are separate allocations.

**Expected compile error**

```k error
struct Labels {
    memory: arena
    title: string in memory
}

fun main() {
    labels: Labels = {title: "Before reset"}
    borrowed := &labels.title
    labels.memory.reset()
    assert(borrowed.len > 0)
}
```

### Preparing and measuring memory

| Method | Meaning |
|---|---|
| `a.reserve(bytes)` | Reserve at least this much total capacity while preserving live data. |
| `a.used()` | Bytes requested, excluding alignment and headers. |
| `a.reserved()` | Total block capacity excluding headers. |
| `a.peak()` | Highest usage over the arena lifetime. |
| `a.growths()` | Number of blocks allocated. |
| `a.reset()` | Clear usage and retain capacity, peak and growth count. |

```k run
fun main() {
    frame: arena
    frame.reserve(65536)
    fps := 120
    text: string in frame = "FPS: {fps}"
    assert(text == "FPS: 120")
    assert(frame.used() > 0 && frame.reserved() >= 65536)
    peak := frame.peak()
    blocks := frame.growths()
    frame.reset()
    assert(frame.used() == 0 && frame.peak() == peak && frame.growths() == blocks)
}
```

Reserve specifies total capacity. It cannot guarantee a single contiguous allocation of any given size. Warm up with a real workload and check `growths`. The engine's Canvas queue uses its own CPU arena, resets it at frame start and restores prepared capacities. The profiler uses a separate arena for text.

Each of the two or three frames in flight has a fixed command arena and CPU staging space for vertices, indices, uniforms and instance data. A slot is reused after its fence signals. An occupied slot returns a busy result without waiting or resetting memory. Choose capacity at device creation. Requests beyond the limit return an error. Once data has been copied to staging, the CPU queue can be cleared. A backend that reads CPU memory directly must keep it alive until the GPU finishes.

The profiler reports CPU arena usage, reserve, peak, new blocks per frame, in-flight arena memory, occupied slots and the last completed submission. These counters cover staging, commands and sorting. Driver allocations, total GPU memory, FPS and CPU or GPU timing require separate measurements.
