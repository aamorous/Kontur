## Installation and your first program

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#start) · [All chapters](../../doc.md)

**In the browser**, press **Run** below the program, or use Ctrl+Enter or ⌘+Enter. The editor shows diagnostics next to the affected line. Examples marked **Native environment** require a local compiler.

**On your computer**, install Clang. On macOS, run `xcode-select --install` if needed. If `kontur` is already on your PATH, skip ahead to `hello.k` and use `kontur` in place of `./lang/kontur`. To bootstrap the compiler, run the following command from the repository root with GCC or Clang. On Windows use MinGW-w64 and name the output `lang/kontur.exe`.

```sh
cc -O2 -pthread lang/kontur.c -lm -o lang/kontur
```

Save the program as `hello.k` in the repository root.

```k run
import "std:fmt"

fun main() {
    name := "world"
    fmt.println("Hello, {name}!")  // Embed a value directly in the string.
}
```

Run it from the same directory. A release build uses Clang and LLVM verification tools.

```sh
./lang/kontur run hello.k
./lang/kontur build hello.k -o hello
./hello
```

- Save source files as UTF-8 with the `.k` extension. Identifiers, strings and comments support Unicode.
- A newline ends a statement. You can put the opening brace on the same line or the next one.
- `import "std:fmt"` brings the standard formatting package into this file.
