# Install Kontur

[Русский](install.ru.md) · [Back to the repository](../README.md)

Try the [interactive book](https://aamorous.github.io/Kontur/en.html) in a modern browser with WebAssembly and Web Workers. For offline use, keep `docs/kontur-web.js` alongside `docs/index.html`, `docs/en.html` and `docs/ru.html`.

## Linux and macOS

Install Git, Clang and the system C headers. On macOS, `xcode-select --install` installs Apple's Command Line Tools. On Debian and Ubuntu, the packages are `git`, `clang` and `build-essential`.

```sh
git clone https://github.com/aamorous/Kontur.git
cd Kontur
clang -O2 -pthread lang/kontur.c -lm -o lang/kontur
./lang/kontur run examples/tasks.k
```

The last line prints `25`. The first invocation can take longer because the bootstrap compiler builds and caches the working compiler. On Linux, GCC can also bootstrap the compiler. Keep Clang available for native release checks. If your environment selects a different C compiler, pass `--cc clang` to the build command.

To use `kontur` outside this directory, run `./lang/kontur self install` and open a new terminal. You can also keep using `./lang/kontur` directly.

## Windows

Use an x64 MinGW-w64 toolchain with GCC, Clang, a matching C runtime and Git. Open a terminal with these tools on PATH.

```powershell
git clone https://github.com/aamorous/Kontur.git
Set-Location Kontur
gcc -O2 -pthread lang/kontur.c -lm -o lang/kontur.exe
.\lang\kontur.exe run examples/tasks.k
```

## Your first program

Save this as `hello.k` at the root of the checkout.

```k
import "std:fmt"

fun main() {
    fmt.println("Hello, Kontur!")
}
```

```sh
./lang/kontur run hello.k
./lang/kontur build hello.k -o hello
./hello
```

Use `run` for development and `build` to create a release executable. A native release verifies LLVM IR and analyzes imported C or C++ before linking. For Android, Apple platforms, graphics and other cross targets, check the required SDKs and drivers with `./lang/kontur info`. This repository distributes sources. Target SDKs, platform-specific tools and complete games are separate downloads.

## Graphics projects

The full compiler includes the engine source and an editable starter. Create the files or inspect the template without a graphics SDK.

```sh
./lang/kontur init --engine --print
./lang/kontur init --engine cube
```

To compile the cube, install `glslangValidator`, `spirv-opt`, `spirv-val` and `spirv-cross` on PATH, or point `KONTUR_SHADERC` at a compatible `kontur-shaderc` executable. The public repository omits the prebuilt shader tool archives. Some targets need additional tools such as the Metal compiler in Xcode. See the [shader reference](https://aamorous.github.io/Kontur/en/graphics/SHADERS.html#tools).

On Debian and Ubuntu, the default OpenGL project also needs development headers for X11, XInput, XRandR, OpenGL and ALSA. Install `libx11-dev`, `libxi-dev`, `libxrandr-dev`, `libgl-dev` and `libasound2-dev`.

```sh
./lang/kontur check cube/main.k
./lang/kontur run cube
```

Running the project opens a window and needs a working graphics driver. The command-line examples above work without these tools.

## Language

Compiler messages and help default to English. Use `--lang ru` for one command or set `KONTUR_LANG=ru` in your environment. An explicit flag wins. The compiler leaves program arguments after `--` alone.

```sh
./lang/kontur --help
./lang/kontur --lang ru check examples/hello.k
KONTUR_LANG=ru ./lang/kontur --lang en info
./lang/kontur run examples/args.k -- Alex
```

The language setting controls compiler messages. The compiled program, including the runtime and library error strings it uses, keeps its own text. The [English](https://aamorous.github.io/Kontur/en.html) and [Russian](https://aamorous.github.io/Kontur/ru.html) editions of the book use the same compiler.

## Check your installation

```sh
./lang/kontur test
./lang/kontur test tests/diagnostics --plain --strict-c
./lang/kontur test tests/regressions --strict-c
./lang/kontur test tests/regressions --plain --strict-c
```

The first command runs [three built-in tests](../source/runtime/smoke.k) in a checkout without the development suite. Expect `3 tests, 0 failed`. The other commands exercise [diagnostics](../tests/diagnostics/) and [regressions](../tests/regressions/).

The default native tests use AddressSanitizer and UndefinedBehaviorSanitizer. On macOS, leak detection defaults to off for compatibility with Apple Clang. An existing `ASAN_OPTIONS` setting takes precedence. Use `--plain` for an optimized test run without sanitizers and `--strict-c` to treat C warnings as errors.

Next, try the [examples](../examples/) or explore [the compiler source](source.en.md).
