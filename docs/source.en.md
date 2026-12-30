# Inside the compiler

[Русский](source.md) · [Build from source](install.md)

The editable compiler lives in [lang/kontur.c](../lang/kontur.c). Its first section contains Kontur code grouped under `//@file` markers. The native bridge, embedded files and a generated C bootstrap section follow it. That layout allows a C compiler to bootstrap Kontur from one source file.

The [source directory](../source/) mirrors individual sections for browsing. Edit the corresponding section in `lang/kontur.c` and keep its mirror in sync.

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

## Bootstrap and check

From the repository root, build a compiler and ask it to build the next generation.

```sh
clang -O2 -pthread lang/kontur.c -lm -o lang/kontur
./lang/kontur self seed --check
./lang/kontur self build --cc clang --check -o ./kontur
./kontur self verify-ir
./kontur run examples/tasks.k
```

The bootstrap compiler translates the Kontur implementation into C. The next generation repeats the translation. The `--check` flag compares the two C outputs. This checks reproducibility. Use program tests alongside these checks to test behavior.

## Follow a program

```sh
./lang/kontur self file compiler/loans.k
./lang/kontur ir examples/loops.k --pretty --optimized
./lang/kontur c examples/loops.k
```

The last two commands show the optimized intermediate representation and readable C for the same source. See the [contribution guide](../CONTRIBUTING.md) for the update sequence.
