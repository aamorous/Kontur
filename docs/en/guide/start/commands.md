## Commands

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#commands) · [All chapters](../../doc.md)

| Command | Purpose |
|---|---|
| `kontur run file.k -- args` | Compile with Clang and pass arguments to the program. |
| `kontur init --engine game` | Create a game with settings in `game/main.k`. |
| `kontur setup android` | Set up the SDK and NDK for [building APKs](https://aamorous.github.io/Kontur/en.html#android-build). |
| `kontur setup shaders` | Build the [OpenGL and Vulkan tools](https://aamorous.github.io/Kontur/en/graphics/SHADERS.html#tools) from GitHub. Use `--check` to verify or `--remove` to uninstall. |
| `kontur analyze main.k` | Find potentially expensive operations without running the program. |
| `kontur profile main.k` | Run the program and [measure costs](https://aamorous.github.io/Kontur/en.html#speed). |
| `kontur build file.k -o game` | Build with `-O3`. Choose `--debug` for debugging, `--asan` for AddressSanitizer or `--tsan` for ThreadSanitizer. |
| `kontur build file.k --os android` | Cross-compile. Use `--os web` for WebAssembly or `--arch arm64` to select the architecture. |
| `kontur build game.k --shared --dev` | Build a shared library with `export fun` for the engine. |
| `kontur build file.k --pgo` | Gather a profile by running the program, then rebuild with that profile. |
| `kontur build file.k --cpu native` | Target this machine's CPU features, such as AVX2 or AVX-512. |
| `kontur test [paths…]` | Run the specified programs and `@test` cases. Failures set a nonzero exit code. Use `--tsan` for ThreadSanitizer, `--strict-c` to treat C warnings as errors and `--seed N` for repeatable scheduling. |
| `kontur check file.k` | Check source and return JSON diagnostics for editors. |
| `kontur check file.k --copies` | Show where and why the compiler copies values. |
| `kontur fmt [--check] [paths]` | Format code or check its formatting. |
| `kontur lsp` | Start the language server for live diagnostics, suggestions and jump to definition. |
| `kontur debug file.k` | Debug with GDB using `.k` line numbers and Kontur values. |
| `kontur c file.k` | Print readable C with source locations. |
| `kontur c file.k --split dir` | Write `main.c` and `kontur_runtime.h` separately. |
| `kontur c file.k --raw` | Inspect the C representation used internally for builds. |
| `kontur bind "SDL3/SDL.h" sdl` | Show how `import sdl "SDL3/SDL.h"` looks in Kontur. |
| `kontur verify file.k function` | Check source, optimized MIR and machine code for supported operations. |
| `kontur pack dir -o archive.zip` | Archive a directory or file. Single files also support gzip and XZ. |
| `kontur unpack archive.zip -o dir` | Extract to a new path with a size limit. |
| `kontur self build --minimal` | Build a compact native compiler without the engine. |
| `kontur self web -o site` | Export the browser compiler for a website. |
| `kontur self docs` | Build the book and check its examples in a documentation checkout. |
| `kontur info [file.k]` | List C toolchains and the cache. Pass a file to inspect packages, generated C and runtime dependencies. |

The compiler defaults to English. Use `kontur --lang ru check main.k` for Russian diagnostics or set `KONTUR_LANG=ru` in your environment. The command-line flag takes precedence. Arguments after `--` go to your program unchanged.

Native builds use Clang. To select it explicitly, pass `--cc clang`. See [archives](https://aamorous.github.io/Kontur/en.html#archives) and [compiler distribution](https://aamorous.github.io/Kontur/en.html#distribution) for detailed commands.

Declare `fun main(args: list[string])` to read arguments. The executable name is `args[0]`. The first user argument is `args[1]`. Pass arguments after `--` when using `kontur run`. The entry point may also return `void or string`.

```k
import "std:fmt"

fun main(args: list[string]) {
    for i in 1..args.len {
        fmt.println(args[i])
    }
}
```

`kontur run main.k -- "two words"` prints `two words`. If you do not need arguments, use `fun main()`.

For a smaller release binary, use `kontur build game.k --size`. This selects `-Os` in place of `-O3`. Debug, ASan and TSan builds retain their usual checks and optimization settings. The flag leaves syntax and ownership rules unchanged.

### Reading generated C

Split the output to see how Kontur translates a loop, a call or a `defer`. On Linux you can compile the exported program with your system compiler from the repository root.

```sh
./lang/kontur c lang/docs/examples/02_fizzbuzz.k --split .build/fizzbuzz-c
cc -std=c99 -O2 -pthread .build/fizzbuzz-c/main.c -lm -o .build/fizzbuzz-c/demo
.build/fizzbuzz-c/demo
```

In `main.c`, function comments point to the source file and position. The `kv_` prefix keeps local names separate from C header names. The header `kontur_runtime.h` holds types, declarations, standard packages and helper functions. Compile only `main.c` and supply any required external headers, sources and link flags. Each export regenerates both files. The compiler stops before overwriting unrelated files.

Without `--split`, you get one file. Its first comment gives the line where the program begins. Search for `/* Kontur program */` to find it. The `--debug` flag enables overflow checks. Use `--raw` to study optimizations in the representation used for building, testing and debugging, including internal names, temporaries and settings for the selected mode.

### Build cache and intermediate code

```text
kontur build game.k --incremental --cache-info
kontur build game.k --no-cache
kontur ir game.k --hir
kontur ir game.k --mir
kontur ir game.k --optimized
kontur ir game.k --asm --function minimum
kontur compare game.k minimum --no-inline --branchless
```

Use `--asm` for MIR with short instructions and local labels. For example, `cmp a, b` followed by `jl .less` jumps to `.less` when `a < b`. The default is optimized MIR. Add `--mir` to see the earlier form and `--source` for locations. Omitting `--function` shows every function. The actual machine instructions depend on the target and C compiler.

The [compare command](https://aamorous.github.io/Kontur/en/toolchain/IR.html#compare) shows both MIR stages, the C body and the disassembled ELF symbol. Add `--branchless` to check the symbol for conditional jumps. Ordinary `build` and `run` commands skip disassembly.

Native Clang builds reuse object files. Each key includes compiler version and settings, flags, environment and the exact preprocessed source. Linking runs again. Set `KONTUR_CACHE` to choose the cache directory. Otherwise Kontur uses your system's user cache. The environment variables `KONTUR_NO_CACHE=1` and `KONTUR_CACHE_INFO=1` mirror the command-line options and also apply to `run` and `test`.

Regular builds cache HIR, MIR, optimized MIR and C for supported functions. The compiler can reuse semantic annotations for self-contained scalar functions with one `return`. On Linux with Clang, `--incremental` can also compile independent scalar functions in separate native units. Use `kontur build game.k` to build or `kontur run game.k` to build and run. The [IR guide](https://aamorous.github.io/Kontur/en/toolchain/IR.html) describes supported operations and cache invalidation.

### Source files and imports

A program needs only `.k` source files. Kontur ignores `kontur.toml`. With no path, `kontur build`, `kontur run` and `kontur check` work in the current directory. You can also give a path to `main.k` or a directory.

```sh
kontur run main.k
kontur build . -o build/app
kontur build main.k --os android --arch arm64
```

Import a package by name or use `./` and `../` for paths relative to the importing file.

```text
import "std:fmt"             // The compiler includes the standard library.
import "./lib/inventory"     // A package in a directory.
import math2 "../shared/math.k" // A single source file.
```

Kontur finds packages by directory layout. With `project.manifest`, use `app:world` to import `scripts/world/`. In older layouts, `app:` points to `lib/` or `kapp/lib/`. Other prefixes include `engine:` for engine packages, `backends:` for graphics backends and `vendor:` for dependencies in `vendor/`.

```kontur
import "textedit"                       // Works when the package name is unique.
import edit "engine:textedit"            // Explicit source and local alias.
import other_edit "vendor:textedit"      // A different package with the same name.
```

This complete example uses only standard imports.

```k run id=standard-imports
import "std:fmt"
import "std:strings"

fun main() {
    message := strings.to_upper("hello")
    fmt.println(message)
}
```

For short names, Kontur checks the neighboring path and standard roots for the app, engine and dependencies. If several packages match, the compiler lists ways to disambiguate. Use `./textedit` to force a neighboring package. Aliases are local to a file. Two aliases for the same canonical path share global state.

An application's root is marked by `project.manifest`. For a standalone program use the directory containing its entry point. Engine packages are embedded in `kontur.c`. To inspect them, run `kontur self engine --path` and open `src`. Set `KONTUR_ENGINE` to use an external SDK. Engine imports resolve against the engine's own packages. A qualified name such as `editor:xdisplay` selects a sibling project's library. You can also supply a relative or absolute path. The language server tracks directory changes and new name conflicts.

Importing an individual `.k` file creates a separate module. Repeated imports share its state. The compiler excludes that file from the directory package to avoid including it twice.

To choose a C compiler, use `--cc` or `KONTUR_CC`. Otherwise Kontur finds a toolchain for the target and also checks `CC` for host builds. Use command options for optimization, output, target and definitions.

For native integration, declare C requirements in the source.

```text
when build.os == "linux" {
    @c("lib", "X11", "Xi")
    @c("flag", "-D_POSIX_C_SOURCE=200809L")
}
@c("include", "./native/include")
@c("libdir", "./native/lib")
```

Paths in `include` and `libdir` are relative to the declaring `.k` file. Use `lib` for library names and `flag` for individual compiler and linker arguments. Flag order and repetitions such as `-framework` are preserved. Dependencies contribute their requirements before Kontur reads C headers. For one build, use `--c-include`, `--c-libdir`, `--c-lib` and `--c-flag`.

Web builds detect a neighboring `assets` directory. Add paths with `--asset PATH`. Choose `--asset-mode preload|embed|none`. The `preload` option produces a separate `.data` file and `embed` includes the data in the build. JavaScript output gets a companion HTML page. Kontur keeps an existing custom page.

Define callbacks for `system.Script` in files named `*_script.k`. The compiler checks this even when you supply callbacks through variables and factories. The names `init`, `update`, `draw`, `gui`, `final` and `lifecycle` are file-local in these files unless declared public. You can write `file fun` explicitly. The struct name and state are independent of the filename.

When `game.scripts` in `project.manifest` is missing or set to `"auto"`, the builder discovers callbacks automatically. Add `player_script.k` without editing `main` or writing a factory. With `system.run`, `system.scripts()` builds the requesting package's script list once, in filename order. Imported packages stay inactive until called. Unused trailing arguments can be omitted, as in `fun update(dt: f32)`. The first four callbacks can return `void` or `void or string`. Both `final` and `lifecycle` return `void`. Explicit factory lists still work. See [WASD controls](https://aamorous.github.io/Kontur/en.html#player-wasd) for manual registration.

### Building an Android game

Install JDK 17 or later. On Linux install `curl` and `unzip`. The `setup android` command checks the SDK, prompts for license acceptance and installs missing components. On other systems install the Android Command-line Tools first.

```sh
kontur setup android
kontur init --engine game
cd game
kontur build release android
```

For an existing game, skip template creation and build from the directory containing `main.k`. The template targets ARM64 and writes `.build/android/game.apk`. Use `android.keystore: "@debug"` for testing. For distribution, supply your own key and keep it for updates. See [game settings](https://aamorous.github.io/Kontur/en.html#mobile-scene).
