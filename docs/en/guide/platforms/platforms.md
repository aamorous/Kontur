## Target platforms and when

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#platforms) · [All chapters](../../doc.md)

`when` can test the target, `build.debug` and build flags without an import. In regular expressions that read these settings, add `import "std:build"`. A flag without a value means `true`. Use `=false` to turn it off. Other flag values are strings. An unknown flag is a compile error.

```sh
kontur build game.k --debug -Drenderer=webgpu -DTRACE
kontur check game.k --os web -Drenderer=webgpu
```

```k
when build.debug {
    fun trace() {
        /* debug build */
    }
}
when build.renderer == "webgpu" {
    /* selected backend only */
}
when build.TRACE {
    /* tracing enabled */
}
```

Pass Kontur build flags as `-Drenderer=webgpu -DTRACE`. Set C macros separately with `@c("flag", "-DTRACE")` or `--c-flag "-DTRACE"`. The `run` and `test` commands, `--debug`, `--dev` and sanitizers enable `build.debug`. Use `test --plain` to check a release build.

Kontur defaults to the host platform. Choose `--os linux|windows|macos|android|ios|web` and `--arch amd64|arm64|wasm32` to target another one. The compiler accepts `x64` and `x86_64` for `amd64`, and `aarch64` for `arm64`. For example, `kontur build game.k --os windows` produces `game.exe`. Toolchain discovery looks for MinGW or Zig for Windows, the Android NDK via `ANDROID_NDK_HOME` or `ANDROID_HOME`, `emcc` from emsdk for the web and Xcode on a Mac for macOS and iOS. Zig can target macOS from Linux or Windows. Use `--cc` or `KONTUR_CC` to select a compiler. Android and iOS default to `arm64`. Web builds default to `wasm32` and produce `x.js` and `x.wasm`. Add `-o index.html` to generate a page.

You can write platform-specific code in two ways without a preprocessor.

- **File suffixes.** A package includes `log_android.k` only on Android and `log_linux.k` only on Linux. Other suffixes include `_windows`, `_macos`, `_ios`, `_web`, `_amd64`, `_arm64`, `_wasm32` and `_windows_amd64`.
- **`when` inside a file.** The compiler reads only the selected branch, so other branches can refer to APIs unavailable on this platform. Use `when` around imports, functions, structure fields or statements. A `when` branch adds no scope, so declarations remain visible afterward.

```k run
import "std:fmt"
import "std:build"

when build.os == "windows" {
    import windows "windows.h"

    fun nap(ms: int) { // windows.h is available here
        unsafe {
            windows.Sleep(u32(ms))
        }
    }
} else when build.os == "web" {
    fun nap(ms: int) {}
} else {
    fun nap(ms: int) {}
}

struct Input {
    keys: int
    when build.os == "android" || build.os == "web" {
        touches: int                           // only on the selected target
    }
}

fun main() {
    nap(1)
    inp: Input
    when build.os != "android" && build.os != "web" {
        n := inp.keys + 1
    } else {
        n := inp.touches + 1
    }
    fmt.println("built for {build.os}/{build.arch}: {n}")
}
```

- A `when` condition can include `build.os`, `build.arch`, strings, `true`, `false`, `== != && || !` and parentheses. It needs no import.
- An ordinary `if build.os == "android" { }` with `import "std:build"` also keeps only the selected branch in the final program. Both branches are type-checked, so use it when both are available on every platform.

The compiler catches a misspelled operating system name that would otherwise be false on every target.

**Expected compile error**

```k error
fun main() {
    when build.os == "windos" {
    }
}
```

**Expected compile error**

```k error
fun main() {
    n := 3
    when n > 1 {
    }
}
```

Arguments, including named arguments, are evaluated from left to right in source order. The method receiver comes first and defaults follow explicit arguments. Compound literals and operands follow the same order. `&&`, `||` and `?:` evaluate only what they need. Evaluating a later argument cannot invalidate a borrow passed earlier.

You can use `size_of`, `align_of` and `offset_of` on Kontur types in constants. Native attributes inside `when build.os == "linux"` apply only on Linux. A C source file imported by several packages is linked once.
