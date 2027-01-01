<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/kontur-logo-cream.png">
    <img src="docs/assets/kontur-logo-ink.png" width="320" alt="Kontur">
  </picture>

  **A language for apps, games and servers. Compiles to C. No GC.**

  [Try it in your browser](https://aamorous.github.io/Kontur/en.html#web-maze) · [Book](https://aamorous.github.io/Kontur/en.html) · [Install](docs/install.md) · [Examples](examples/) · [Benchmarks](benchmarks/tasks/) · [Русский](README.ru.md)
</div>

## Why Kontur?

- **C/C++ interop.** Import headers directly. Kontur generates bindings for supported functions.
- **Memory safety.** Ownership, borrowing and automatic cleanup. No lifetime annotations.
- **Built-in game engine.** Hot-reload game logic. Write vertex, fragment and compute shaders in Kontur.
- **Concurrency.** Lightweight tasks, typed channels and a work-stealing scheduler.
- **Embedded database.** Your structs define the schema. Type-checked queries, indexes and transactions. No ORM required.
- **Networking.** Send structs over TCP. Built-in RPC, HTTP and WebSockets.
- **Low-level control.** Arenas, SIMD and inline assembly.
- **Verification.** [`#verify`](https://aamorous.github.io/Kontur/en/toolchain/VERIFY.html) checks properties of supported functions down to machine code.
- **Platforms.** Linux, Windows, macOS, Android, iOS and WebAssembly.

## A taste of Kontur

### Query a leaderboard

```k
call := rpc.receive(conn, max_bytes: 64)?
query: Top = rpc.decode(&call)?
if query.limit < 1 || query.limit > 100 {
    return rpc.reject(call, "Limit must be between 1 and 100")
}

rows := game.players
    .order_by_desc(p -> p.score)
    .limit(query.limit)
    .all()?
return rpc.reply(call, &rows)
```

### Get the top three over TCP

```k
conn := rpc.dial(&address)?

top: list[Player] = rpc.request(conn, Top{limit: 3})?
for i, player in &top {
    fmt.println("{i + 1}. {player.name} — {player.score}")
}
```

The connection closes automatically when its last owner goes out of scope, even if `?` returns early.

[Full client and server](examples/leaderboard_rpc/main.k) · [Database](https://aamorous.github.io/Kontur/en/reference/DATABASE.html)

### Shade the podium

```k
block: model.Mesh

@fragment
fun medal(p: shader.Pixel) -> vec4 {
    light := 0.8 + 0.2 * p.normal.y - 0.25 * p.normal.x
    return vec4{p.color.rgb * light, 1}
}

fun init() -> void or string {
    model.look_at({2.3, 3, 6}, {0, 0.95, 0}, 36)
    cube := model.cube()?
    block = shader.attach(cube, fragment: medal)?
    return model.free(cube)
}
```

One mesh, three draws. The engine supplies the vertex shader.

<img src="docs/assets/podium.png" width="460" alt="A gold podium between silver and bronze steps">

[Full scene](examples/podium/main.k) · [Shader guide](https://aamorous.github.io/Kontur/en/graphics/SHADERS.html) · [Graphics setup](docs/install.md#graphics-projects)

## Two tasks

```k
import "std:fmt"

fun square(n: int) -> int = n * n

fun main() {
    left := task square(3)
    right := task square(4)
    fmt.println(left.wait() + right.wait())
}
```

[Run in your browser](https://aamorous.github.io/Kontur/en.html#task-example)

## 100,000 tasks

The first test starts 100,000 tasks and collects one answer from each. The second sends a number back and forth between two tasks.

| Language | 100k tasks | 100k round trips | Peak RSS |
| --- | ---: | ---: | ---: |
| Kontur | **34.2 ms** | 58.4 ms | **2.47 MiB** |
| Rust (Tokio) | 94.6 ms | **50.5 ms** | 4.50 MiB |
| Go | 61.7 ms | 68.1 ms | 13.49 MiB |
| Java 21 | 207.7 ms | 347.3 ms | 200.43 MiB |

*Linux, four logical CPUs. Medians of 15 timings per test and five peak RSS readings for the whole process. Java uses virtual threads.*

[Full results, including Elixir and Gleam](benchmarks/tasks/) · [Reproduce](benchmarks/tasks/#reproduce)

## Run locally

On Linux or macOS, Clang and [one file](https://raw.githubusercontent.com/aamorous/Kontur/main/kontur.c) are enough to get started. Clone the repository for the examples.

```sh
git clone https://github.com/aamorous/Kontur.git
cd Kontur
clang -O2 -pthread kontur.c -lm -o kontur
./kontur run examples/tasks.k
```

The first run builds and caches the working compiler. The example prints `25`. Keep `kontur.c` next to the bootstrap executable.

On Linux x86-64, `./kontur self build --minimal --with-tcc` makes [a single executable with TinyCC](docs/install.md#kontur-mini-with-tinycc-on-linux-x86-64). Use `./kontur-mini run examples/tasks.k` on a machine with glibc development files.

Compiler messages default to English. Use `--lang ru` for Russian.

[Compiler](source/compiler/) · [Standard library](source/std/) · [Engine](source/engine/) · [Source guide](docs/source.en.md) · [Contributing](CONTRIBUTING.md) · [Apache 2.0](LICENSE) · [Third-party notices](third_party/)
