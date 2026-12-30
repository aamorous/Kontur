# Contributing to Kontur

Start with the [installation guide](docs/install.md) and the [compiler map](docs/source.en.md). A small reproducer and a description of the expected behavior make a bug report especially useful.

## Report a bug

Include your operating system and architecture, the Git revision, the relevant toolchain versions, the exact command and a minimal `.k` file. Include the actual diagnostic or output. Remove private paths, credentials and application data. Compiler diagnostics can be captured in English with `--lang en` or in Russian with `--lang ru`.

## Change the compiler

1. Reproduce the problem on the current revision. Put a focused test in [tests/regressions](tests/regressions/) or [tests/diagnostics](tests/diagnostics/).
2. Edit the appropriate `//@file` section in [lang/kontur.c](lang/kontur.c). Use Kontur for language behavior and native C for platform integration. Keep the matching file under [source](source/) in sync.
3. From the repository root, rebuild the compiler with your edits. A previously installed compiler can carry an older copy of the runtime, even when the only difference is a comment. Use the rebuilt compiler to regenerate the bootstrap section.

```sh
export KONTUR_ROOT="$PWD/lang"
./lang/kontur self fmt
./lang/kontur self toc
clang -O2 -pthread lang/kontur.c -lm -o lang/kontur
./lang/kontur self build --cc clang --check -o ./kontur
./kontur self verify-ir
./kontur self seed --write
./kontur self seed --check
clang -O2 -pthread lang/kontur.c -lm -o lang/kontur
./lang/kontur self seed --check
./kontur test
./kontur test tests/diagnostics --plain --strict-c
./kontur test tests/regressions --strict-c
./kontur test tests/regressions --plain --strict-c
```

When the bootstrap interface itself changes, follow the [self-hosting guide](https://aamorous.github.io/Kontur/en/toolchain/SELF_HOSTING.html). For browser changes, see [Kontur Web](lang/web/README.md). Keep translations of a diagnostic at the same source location and check both languages. A fixture can match an English diagnostic with `// error:` or a Russian diagnostic with `// ошибка:`.

## Share the change

Explain what changed, which tests you ran and which platforms you could verify. Include raw measurements and a reproducible command for performance claims. Keep changes focused and respect the [license](LICENSE) and [third-party notices](third_party/).
