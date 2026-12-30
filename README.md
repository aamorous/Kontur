<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/kontur-dark.svg">
    <img src="docs/assets/kontur-light.svg" width="262" alt="Kontur">
  </picture>

  **A compiled language for apps, games and servers.**

  [Try it in your browser](https://aamorous.github.io/Kontur/en.html#web-maze) · [Book](https://aamorous.github.io/Kontur/en.html) · [Install](docs/install.md) · [Examples](examples/) · [Benchmarks](benchmarks/tasks/) · [Русский](README.ru.md)
</div>

## Why Kontur?

- **Own your data.** The compiler checks who can read or change a value. There’s no garbage collector.
- **Run work in parallel.** Start a task with `task`, wait for its result or send values through a channel.
- **Build a game in one language.** Write game logic and shaders in Kontur. The compiler packages them with the engine.

```k
import "std:fmt"

fun square(n: int) -> int = n * n

fun main() {
    left := task square(3)
    right := task square(4)
    fmt.println(left.wait() + right.wait())
}
```

[Run this example](https://aamorous.github.io/Kontur/en.html#task-example) · [Compare tasks in Kontur, Go, Java, Elixir and Gleam](benchmarks/tasks/)

## Get started

With Git and Clang on Linux or macOS, run

```sh
git clone https://github.com/aamorous/Kontur.git
cd Kontur
clang -O2 -pthread lang/kontur.c -lm -o lang/kontur
./lang/kontur run examples/tasks.k
```

The program prints `25`. Compiler messages default to English. Choose Russian with `--lang ru`.

[Compiler source](docs/source.en.md) · [Contributing](CONTRIBUTING.md) · [Apache 2.0](LICENSE) · [Third-party notices](third_party/)
