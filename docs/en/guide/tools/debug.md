## Debugging

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#debug) · [All chapters](../../doc.md)

**Stack traces.** Debug builds (`kontur run`, `--debug` and `--dev`) show the chain of calls for a panic or a crash such as a stack overflow or invalid memory access. Frames refer to `.k` locations and repeated recursive frames are condensed. Here is a translated example.

```text
panic: tr.k:8:16: index 2 out of bounds (length 2)
stack (most recent call first):
  hit — tr.k:8
  fight — tr.k:14
  main — tr.k:24
```

Build with debug information. On Linux the runtime uses `addr2line`. On Android, resolve module offsets with the NDK's `llvm-addr2line` as described in [Panics](https://aamorous.github.io/Kontur/en.html#panics).

**`debug(...)`** prints values of any type to stderr alongside their source file and line. It needs no import. For long lists, arrays and maps the display stops after 100 entries and reports how many remain. Use `fmt.println` to print an entire list.

```k run
struct Unit {
    name: string
    hp: int
    pos: vec2
    boss: int?
}

fun main() {
    hero: Unit = {name: "Anna", hp: 3, pos: {1, 2}}
    hp := 30
    bonus := 7
    debug(hp + bonus)
    debug("before battle", hero, hp)
    enemies: list[Unit]
    enemies.push({name: "orc", hp: 5})
    debug(enemies)
}
```

- Inspecting a value neither moves nor copies it.
- Each line is written to stderr in one operation to avoid interleaving between threads.

**Debuggers.** The compiler inserts `#line` directives in C so GDB, LLDB and Visual Studio can show `.k` lines and place breakpoints such as `break main.k:12`. Run `kontur debug file.k` to open GDB with strings as text, lists as elements, optionals as values or `none`, and unions showing the active variant.

In GDB, `bt full` restores original argument, local, field, function and enum variant names, including Cyrillic names and `_hidden`. It hides compiler temporaries. Commands such as `info locals` that bypass the frame filter may show internal C names.

**Editor support.** `kontur lsp` starts the language server. It offers live diagnostics, hover information, jump to definition, completion after a dot and `kontur fmt` formatting.

For expression-bodied functions, the first token after `=` gets an `implicitReturn` semantic modifier. It retains its role as a function, variable or other token. The built-in editor uses the return color and a marker beside the line number. External editors need a theme rule for the modifier. For example, in VS Code with an LSP client, use the following rule.

```json
{
    "editor.semanticTokenColorCustomizations": {
        "enabled": true,
        "rules": {
            "*.implicitReturn": {
                "foreground": "#C586C0",
                "bold": true
            }
        }
    }
}
```

Replace the example color with your theme's color for the `return` keyword.

```toml
# Helix: ~/.config/helix/languages.toml
[[language]]
name = "kontur"
file-types = ["k"]
language-servers = ["kontur"]
[language-server.kontur]
command = "kontur"
args = ["lsp"]
```

**Hot reload.** On Linux, `build watch` and `build watch SOURCE` rebuild game scripts and reload them through the engine. The host keeps data, owners, callbacks, the window and GPU resources. The engine handles the ABI, loader and layout checks. Changes to a schema, main file, manifest or native code trigger a host rebuild. In a development build, test `build.hotreload` with `when` to exclude development imports from ordinary builds. See [how reload works and its limits](https://aamorous.github.io/Kontur/en/graphics/api/core/hotreload/README.html). The independent `--shared` option builds a library exposing `export fun` functions. Its host calls `kontur_module_shutdown` before unloading. Mobile and web releases remain single builds.

**Build parallelism.** The compiler considers CPU affinity and Linux cgroup quotas when choosing the number of processes. Override this with `--jobs N` or `KONTUR_JOBS=N`. Use `--jobs 1` for serial builds. On POSIX, separate processes emit byte-identical C for independent functions, compile native files in parallel and link once. Type checking is sequential. C generation also stays sequential on Windows and browser hosts. Emscripten, PGO and Objective-C keep their toolchain-specific steps.
