# Inside the compiler

[Русский](source.md) · [Build from source](install.md)

Edit the files in [source/](../source/). Run `./kontur self pack` in the repository root to regenerate [kontur.c](../kontur.c). That one file contains the compiler, native bridge, runtime, standard packages, engine and the generated C bootstrap. Users can build it with a C compiler alone.

| If you want to follow… | Start here |
| --- | --- |
| Compilation from parsing to C | [entry.k](../source/compiler/entry.k) |
| Tokenization and expression parsing | [lexer.k](../source/compiler/lexer.k) and [expressions.k](../source/compiler/expressions.k) |
| Type checking and ownership | [typecheck_expressions.k](../source/compiler/typecheck_expressions.k) and [loans.k](../source/compiler/loans.k) |
| Source locations and diagnostic reporting | [diagnostics.k](../source/compiler/diagnostics.k) |
| Intermediate representation | [hir_lowering.k](../source/compiler/hir_lowering.k) and [mir_rewrites.k](../source/compiler/mir_rewrites.k) |
| Emission of C expressions | [c_expressions.k](../source/compiler/c_expressions.k) |
| Formatting | [formatter.k](../source/compiler/formatter.k) |
| Standard packages and runtime | [std](../source/std/) and [runtime](../source/runtime/) |
| Native host and filesystem | [native.c](../source/compiler/native.c) |
| Engine and shader code | [engine](../source/engine/) and [shaders](../source/engine/assets/shaders/) |
| Single-file distribution | [self_pack.k](../source/compiler/self_pack.k) and [kontur.c.in](../source/kontur.c.in) |

## Bootstrap and check

From the repository root, build a compiler and ask it to build the next generation.

```sh
clang -O2 -pthread kontur.c -lm -o kontur
./kontur self pack --check
./kontur self seed --check
./kontur self build --cc clang --check -o kontur-next
./kontur-next self verify-ir
./kontur-next run examples/tasks.k
```

The bootstrap compiler translates the Kontur implementation into C. The next generation repeats the translation. The `--check` flag compares the two C outputs. This checks reproducibility. Use program tests alongside these checks to test behavior.

To generate a standalone C file without the engine, run `./kontur self pack --minimal`. The output is `.build/minimal/kontur.c`. To build the size-optimized executable directly, use `./kontur self build --minimal --cc clang -o kontur-mini`. Native programs run with the operating system permissions of the calling process. For untrusted inputs, isolate both compilation and execution.

## Follow a program

```sh
./kontur self file compiler/loans.k
./kontur ir examples/loops.k --pretty --optimized
./kontur c examples/loops.k
```

The last two commands show the optimized intermediate representation and readable C for the same source. See the [contribution guide](../CONTRIBUTING.md) for the update sequence.
