# Install Kontur

[Русский](install.ru.md) · [Back to the repository](../README.md)

Try the [interactive book](https://aamorous.github.io/Kontur/en.html) in a modern browser with WebAssembly and Web Workers. For offline use, keep `docs/kontur-web.js` alongside `docs/index.html`, `docs/en.html` and `docs/ru.html`.

## Single-file build

With Clang and the system C headers installed, download [kontur.c](https://raw.githubusercontent.com/aamorous/Kontur/main/kontur.c) into an empty directory. On Linux or macOS run

```sh
clang -O2 -pthread kontur.c -lm -o kontur
./kontur test
```

Keep `kontur.c` alongside the executable. The first run builds and caches the hosted compiler. The [source tree](../source/) is needed only to change or regenerate the distribution. The following instructions also download the examples.

## Linux and macOS

Install Git, Clang and the system C headers. On macOS, `xcode-select --install` installs Apple's Command Line Tools. On Debian and Ubuntu, the packages are `git`, `clang` and `build-essential`.

```sh
git clone https://github.com/aamorous/Kontur.git
cd Kontur
clang -O2 -pthread kontur.c -lm -o kontur
./kontur run examples/tasks.k
```

The last line prints `25`. The first invocation can take longer because the bootstrap compiler builds and caches the working compiler. On Linux, GCC can also bootstrap the compiler. Keep Clang available for native release checks. If your environment selects a different C compiler, pass `--cc clang` to the build command.

To use `kontur` outside this directory, run `./kontur self install` and open a new terminal. You can also keep using `./kontur` directly.

## Kontur Mini with TinyCC on Linux x86-64

A single executable can check, build and run ordinary Kontur programs. To create it from a fresh checkout, install Clang, the C development files, Make, binutils, curl, tar and gzip. Installing xz-utils avoids building the full hosted compiler just to compress the library.

```sh
clang -O0 -pthread kontur.c -lm -o kontur
./kontur self build --minimal --with-tcc
./kontur-mini run examples/tasks.k
./kontur-mini build examples/hello.k -o hello
./hello
```

The first command bootstraps Kontur. Skip it if you already have a matching compiler. Only `--with-tcc` fetches the [pinned TinyCC source archive](https://codeload.github.com/TinyCC/tinycc/tar.gz/f830a1697e159056b75de40a60464bc43ee670a3). Kontur checks SHA-256 before extracting it, caches the archive under `KONTUR_CACHE/tinycc` and statically links libtcc. For an offline build set `KONTUR_TCC_ARCHIVE` to a local copy of that archive. The same checksum check applies.

Copy only `kontur-mini` to a compatible x86-64 Linux system with glibc and its development files (`libc6-dev` on Debian and Ubuntu). Running the compiler needs no downloads. Its `run` and default `build` use TinyCC for checked development builds. Each build writes the bundled headers and runtime archive to a private temporary directory and removes them after linking. The compiler launches the executable in a separate process. Use `./kontur-mini info` to check the selected compiler. Explicit `--cc`, `KONTUR_CC` and `CC` settings take precedence.

Use `./kontur-mini build examples/hello.k --release --cc clang` for an optimized release. LLVM verification, native import analysis, sanitizers, inline assembly and programs with `#verify` require the Clang path. TinyCC rejects unsupported checks. To test the embedded compiler without external compilers on PATH, run `./kontur-mini run tests/mini/embedded.k -- ./kontur-mini` from the repository root.

A child process inherits the caller's permissions. For untrusted input, isolate compilation and execution separately, restrict file and network access, clear the environment and limit time, memory, processes and output. See the [redistribution notes](../third_party/README.md) before shipping a build with TinyCC.

## Windows

Use an x64 MinGW-w64 toolchain with GCC, Clang, a matching C runtime and Git. Open a terminal with these tools on PATH.

```powershell
git clone https://github.com/aamorous/Kontur.git
Set-Location Kontur
gcc -O2 -pthread kontur.c -lm -o kontur.exe
.\kontur.exe run examples/tasks.k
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
./kontur run hello.k
./kontur build hello.k -o hello
./hello
```

Use `run` for development and `build` to create a release executable. A native release verifies LLVM IR and analyzes imported C or C++ before linking. For Android, Apple platforms, graphics and other cross targets, check the required SDKs and drivers with `./kontur info`. This repository distributes sources. Target SDKs, platform-specific tools and complete games are separate downloads.

## Graphics projects

The full compiler includes the engine source and an editable starter. Create the files or inspect the template without a graphics SDK.

```sh
./kontur init --engine --print
./kontur init --engine cube
```

For OpenGL and Vulkan, run the following command once. It needs `curl`, CMake 3.22.1 or later, a C++17 compiler, a build tool such as Make or Ninja, and Python 3.

```sh
./kontur setup shaders
```

On Windows use `.\kontur.exe setup shaders`. With MinGW-w64 and `mingw32-make`, set `$env:CMAKE_GENERATOR = "MinGW Makefiles"` in PowerShell first.

Kontur downloads pinned sources from [glslang](https://github.com/KhronosGroup/glslang), [SPIRV-Tools](https://github.com/KhronosGroup/SPIRV-Tools), [SPIRV-Headers](https://github.com/KhronosGroup/SPIRV-Headers) and [SPIRV-Cross](https://github.com/KhronosGroup/SPIRV-Cross), checks each archive’s SHA-256, then builds four tools in your user cache. The first build can take tens of minutes. Subsequent runs reuse a verified installation. Ordinary builds never download shader tools.

- `kontur setup shaders --check` verifies the local files, runs the four tools offline and prints the installation directory.
- `kontur setup shaders --remove` removes the Kontur installation for this host. Your system tools stay in place.

The [engine shaders](../source/engine/assets/shaders/) ship as Kontur source. The tools live in `shader-tools/khronos/<os>-<arch>/bin` under `KONTUR_CACHE`. The default cache is `~/.cache/kontur` on Linux and macOS (or `$XDG_CACHE_HOME/kontur`) and `%LOCALAPPDATA%\kontur` on Windows.

If you already have `glslangValidator`, `spirv-opt`, `spirv-val` and `spirv-cross` on PATH, skip setup. You can also set `KONTUR_SHADERC` to a compatible dispatcher. WebGPU, Direct3D and Metal can require [additional tools](https://aamorous.github.io/Kontur/en/graphics/SHADERS.html#tools).

On Debian and Ubuntu, the default OpenGL project also needs development headers for X11, XInput, XRandR, OpenGL and ALSA. Install `libx11-dev`, `libxi-dev`, `libxrandr-dev`, `libgl-dev` and `libasound2-dev`.

```sh
./kontur check cube/main.k
./kontur run cube
```

Running the project opens a window and needs a working graphics driver. The command-line examples above work without these tools.

## Language

Compiler messages and help default to English. Use `--lang ru` for one command or set `KONTUR_LANG=ru` in your environment. An explicit flag wins. The compiler leaves program arguments after `--` alone.

```sh
./kontur --help
./kontur --lang ru check examples/hello.k
KONTUR_LANG=ru ./kontur --lang en info
./kontur run examples/args.k -- Alex
```

The language setting controls compiler messages. The compiled program, including the runtime and library error strings it uses, keeps its own text. The [English](https://aamorous.github.io/Kontur/en.html) and [Russian](https://aamorous.github.io/Kontur/ru.html) editions of the book use the same compiler.

## Check your installation

```sh
./kontur test
./kontur test tests/diagnostics --plain --strict-c
./kontur test tests/regressions --strict-c
./kontur test tests/regressions --plain --strict-c
```

The first command runs [three built-in tests](../source/runtime/smoke.k) in a checkout without the development suite. Expect `3 tests, 0 failed`. The other commands exercise [diagnostics](../tests/diagnostics/) and [regressions](../tests/regressions/).

The default native tests use AddressSanitizer and UndefinedBehaviorSanitizer. On macOS, leak detection defaults to off for compatibility with Apple Clang. An existing `ASAN_OPTIONS` setting takes precedence. Use `--plain` for an optimized test run without sanitizers and `--strict-c` to treat C warnings as errors.

Next, try the [examples](../examples/) or explore [the compiler source](source.en.md).
