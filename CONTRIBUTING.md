# Contributing to Kontur

Start with the [installation guide](docs/install.md) and the [compiler map](docs/source.en.md). A small reproducer and a description of the expected behavior make a bug report especially useful.

## Report a bug

Include your operating system and architecture, the Git revision, the relevant toolchain versions, the exact command and a minimal `.k` file. Include the actual diagnostic or output. Remove private paths, credentials and application data. Compiler diagnostics can be captured in English with `--lang en` or in Russian with `--lang ru`.

## Change the compiler

1. Reproduce the problem on the current revision. Put a focused test in [tests/regressions](tests/regressions/) or [tests/diagnostics](tests/diagnostics/).
2. Edit the files in [source/](source/). For a new module, add its `//@include` and `//@end` lines to [source/kontur.c.in](source/kontur.c.in) in the appropriate section. A `.base64` suffix in the template embeds the original file as bytes. Only declared inputs ship in the compiler.
3. From the repository root, use the previous compiler to regenerate [kontur.c](kontur.c). Commit it together with the edited files. Review the source diff first.

```sh
clang -O0 -pthread kontur.c -lm -o kontur
./kontur self pack --cc clang
clang -O0 -pthread kontur.c -lm -o kontur
./kontur self pack --check
./kontur self fmt --check
./kontur self seed --check
./kontur self build --debug --cc clang --check -o kontur-next
./kontur-next self verify-ir
./kontur-next test
./kontur-next test tests/diagnostics --plain --strict-c
./kontur-next test tests/regressions --strict-c
./kontur-next test tests/regressions --plain --strict-c
```

`self pack` refreshes the contents and the bootstrap code in a staging directory. It checks that a changed compiler can regenerate its own seed before replacing the distribution. `self pack --check` compares the assembled file byte for byte without updating the checkout. `self pack --minimal` writes a separate language-only source to `.build/minimal/kontur.c`.

When the bootstrap interface itself changes, follow the [self-hosting guide](https://aamorous.github.io/Kontur/en/toolchain/SELF_HOSTING.html). For browser changes, see [Kontur Web](source/web/README.md). Keep translations of a diagnostic at the same source location and check both languages. A fixture can match an English diagnostic with `// error:` or a Russian diagnostic with `// ошибка:`.

## Share the change

Explain what changed, which tests you ran and which platforms you could verify. Include raw measurements and a reproducible command for performance claims. Keep changes focused and respect the [license](LICENSE) and [third-party notices](third_party/).
