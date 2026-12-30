# Kontur Web

[Русский](README.ru.md) · [Try the editor](https://aamorous.github.io/Kontur/en.html) · [Keyboard example](../../examples/keyboard.k)

Kontur Web checks, formats and runs Kontur source inside a browser worker. The [book](../docs/README.md) ships a self-contained compiler in [docs/kontur-web.js](../../docs/kontur-web.js). You can copy that file next to your HTML page. The engine and Android SDK are excluded.

## Build and export

To regenerate the compiler you need a native Kontur build, Git, make, llvm-ar, a WebAssembly C toolchain and the XCC dependencies. See the [distribution chapter](https://aamorous.github.io/Kontur/en.html#distribution). From the repository root, run

```sh
clang -O2 -pthread lang/kontur.c -lm -o lang/kontur
./lang/kontur self web --refresh
./lang/kontur self web -o public
```

| Command | Result |
| --- | --- |
| `kontur self web -o public` | A loader that fetches a versioned binary on demand |
| `kontur self web --single -o offline` | One file for online or offline use |
| `kontur self web --xz -o small` | A smaller archive with additional decoding work |
| `kontur self web --xz --single -o portable` | The XZ payload and decoder in one file |

The XZ export uses the same encoder as `kontur pack`. Running `--refresh` builds a WebAssembly decoder and stores it in the development bundle. Only XZ exports include that decoder.

Include `<script src="kontur-web.js"></script>` as an ordinary script. For a split export, publish the corresponding `kontur-web-<hash>.bin` next to it. Serve the binary as `application/octet-stream` without adding a gzip content encoding to the already compressed payload. Retain older binaries while cached loaders may still reference them.

The browser needs WebAssembly and Web Workers. Gzip exports also require `DecompressionStream`. Your content security policy must allow the script, WebAssembly, a worker created from a blob URL and any archive fetch. Isolate untrusted programs on a separate origin without access to user data.

## Check, format and run

The loader exposes `window.KonturWeb`. Set `<html lang="en">` for English or `<html lang="ru">` for Russian diagnostics. Each request reads the current document language. The default is English.

```k
import "std:fmt"

fun double(n: int) -> int = n * 2

fun main() {
    fmt.println(double(21))
}
```

1. Check `KonturWeb.available`.
2. Pass the source to `KonturWeb.tool(source, ["check", "/work/example.k", "--os", "web", "--debug"])`. The promise returns `code`, `out` and `err`. Parse `out` as JSON to read `diagnostics`.
3. Use `KonturWeb.tool(source, ["fmt", "/work/example.k"])` to format the source. The `file` property holds the new text. The worker accepts both `/work/example.k` and the original `/work/пример.k` in either language.
4. Call `KonturWeb.run(source, onMessage, 10000, 30000)` for a 10-second execution limit and a separate 30-second build limit. The promise reports submission and startup failures. Wait for the completion event in `onMessage`.
5. To cancel, call `KonturWeb.stop()`. Wait for the previous job to finish before starting another one.

| `message.kind` | Editor behavior |
| --- | --- |
| `built` | The build succeeded and the program is starting. |
| `out`, `err` | Append `text` as plain text to the corresponding output panel. |
| `frame` | Show the new frame and separate `stderr`. Accept input when `waiting` is true. |
| `done` | Show the exit code. The example prints 42. |
| `error`, `cfail`, `crash` | Display the diagnostic in `text`. |
| `timeout`, `stopped` | Enable the run button and report the stop. |

## Interactive input

Declare `export fun kontur_on_key(key: i32) -> bool` to receive keys after `main` runs. The worker sends a frame after `main` and after each callback. If the frame has no text, you can keep the previous one. Returning `true` waits for another key. Returning `false` exits with code 0.

While `waiting` is true, pass a printable ASCII code from 32 to 126 to `KonturWeb.sendKey(code)`. It returns true when the key is accepted. The worker processes keys in order, with at most 16 pending keystrokes. Waiting for input does not count toward the execution limit. Each callback has its own `limitMs`. Pass `buildMs` to give `main` a budget separate from compilation.

The [WASD maze](https://aamorous.github.io/Kontur/en.html#web-maze) keeps its state between frames and draws with `fmt`.

## Test

Run `node lang/web/check.cjs` with Playwright and Chromium installed. Set `CHROMIUM` to override the executable path. You can pass additional export directories to test their bundles as well. See the [integration test](check.cjs), [loader](loader.js) and [worker](worker.js).
