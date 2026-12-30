## C and unsafe

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#c) · [All chapters](../../doc.md)

### Importing a C header as a package

Give a C header an import name to use it as a package. Kontur preprocesses it with the chosen C compiler and imports functions, structures, enums and numeric `#define` constants. It strips the prefix, so `SDL_CreateWindow` becomes `sdl.CreateWindow`. The compiler also links the library.

**Requires a native build**
A native project with SDL3 installed. The browser cannot import C headers.

```k native requires=A native project with SDL3 installed. The browser cannot import C headers.
import sdl "SDL3/SDL.h"

@safe sdl.Init, sdl.Quit, sdl.Delay      // these functions have been marked safe to call

fun main() {
    sdl.Init(sdl.INIT_VIDEO)
    defer sdl.Quit()
    unsafe {
        w := sdl.CreateWindow("Game", 800, 600, 0)   // the literal becomes a C string
        r := sdl.CreateRenderer(w, {})                // {} — NULL
        e: sdl.Event
        for sdl.PollEvent(addr(e)) {
            if e.type == sdl.EVENT_QUIT {
                return
            }
        }
    }
}
```

- Mark audited functions with `@safe sdl.GetTicks, sdl.Delay`. Call other functions inside `unsafe { }` because the compiler cannot infer how they access memory.
- A `const char *` parameter accepts a Kontur string. The compiler adds a trailing zero.
- A C array field such as `char deviceName[256]` becomes `u8[256]`. Use `string(p.deviceName)` to read it as text. You can call a function pointer as `fun(...)` or assign a function to it. A function pointer typedef is a type. Inside `unsafe`, `vk.PFN_vkCreateDevice(p)` converts an address to a callable function.
- Prefix removal also works without an underscore. `vkCreateInstance` becomes `vk.CreateInstance` and `VkInstance_T` becomes `vk.Instance_T`.
- Preview the bindings with `kontur bind "SDL3/SDL.h" sdl`. For a local `import gm "game.h"` the compiler also builds `game.c`. On Apple platforms a neighboring `game.m` takes precedence when present. You may also import `"game.m"` explicitly. Use Clang or GCC with Objective-C support. The compiler links `libobjc` automatically.
- Without an explicit name, `import "string.h"` exposes `string.memcpy` and `import "vulkan/vulkan.h"` uses `vulkan`. Provide an alias when the name conflicts or the filename is an invalid identifier such as `3d.h`.

A C integer parameter accepts any Kontur integer type. Every build checks whether the value fits the target C type. Use `as` for deliberate truncation. C integer results widen to `i64` or `u64`, so calls using `size_t`, `long` or `GLsizeiptr` work across Linux, Windows and the web. Fields, arrays, pointers and output parameters retain their native sizes. Storing the result as `i32` or `u32` requires explicit narrowing. You can discard a C return value without writing `_ =`.

Imports also expose globals such as `stdio.stdout`, `errors.errno` and `extern int x`. Write them inside `unsafe`. Kontur variables and fields are insulated from C macros. When a C type name conflicts with a built-in type, the compiler adds an underscore. For example, `lib_box` becomes `lib.box_`. The same applies to `list_`, `map_`, `str_` and `vec2_`.

### Wrappers with @resource, @errors and @wrap

Three declarations help you wrap a C library. `@resource` owns a C pointer and releases it once. `@errors` identifies the source of error messages. `@wrap` creates a Kontur function with type conversions and checks for `NULL` or `false`. For an integer status, specify the failure condition with `void or string fail negative`, `void or string fail nonzero` or `void or string fail zero`.

**Requires a native build**
A native project with SDL3 installed. The browser cannot import C headers.

```k native requires=A native project with SDL3 installed. The browser cannot import C headers.
import sdl "SDL3/SDL.h"

@resource Window = sdl.Window, drop sdl.DestroyWindow
@errors sdl = sdl.GetError
@wrap create_window = sdl.CreateWindow(title, w, h, flags) Window or string
@wrap window_size = sdl.GetWindowSize(win, out w, out h) int, int
@wrap update = sdl.UpdateTexture(tex, {}, pixels: list[u8]) void or string fail negative

fun start() -> void or string {
    win := create_window("Kontur", 800, 600, 0)?
    w, h := window_size(win)
    return ok
}                               // SDL_DestroyWindow(win) runs once at scope exit
```

- List `@wrap` arguments in C parameter order. A name introduces a wrapper parameter. A `const char *` maps to `string`, a resource pointer to its resource type, and an `int` to `int`. Use `out x` to receive a value via a pointer and `data: string` or `data: list[u8]` for a pointer and length. Other values such as `0` or `{}` pass through.
- With `T or string` or `void or string`, `false` and `NULL` produce `fail message`. An integer result needs `fail negative|nonzero|zero`. The `@errors` function supplies the message. Use `(A, B) or string` for multiple success values.
- Resources move. The built-in `.clone()` is unavailable. If the C library supports duplication, expose a function such as `duplicate(window)` and handle any error. Constructing `Window{ptr: p}` or writing `.ptr` requires `unsafe`.
- A raw pointer in `@wrap` is a compile error. Declare a resource, an output parameter or a buffer. You must verify that C retains no borrowed strings or buffers after the call and that the wrapper owns the returned resource. If C retains a pointer or ties one resource to another, write a wrapper that keeps the owner alive and limits `unsafe` to the native calls.

### Explicit declarations and unsafe code

Native imports of math.h and string.h.

```k run native requires=Native imports of math.h and string.h.
import "std:fmt"
import "std:temp"
import "math.h"
import "string.h"

@safe extern fun sqrt(x: f64) -> f64           // audited for use outside unsafe

extern fun strlen(s: ptr[u8]) -> u64           // requires an unsafe block

fun main() {
    fmt.println("{sqrt(2):.4}")
    nums: i32[4]
    unsafe {
        n := strlen(temp.cstr("Start"))       // append a terminating zero
        p: ptr[i32] = addr(nums[0])            // addr(x) returns the address of x
        p[1] = 9                             // unchecked memory access
        fmt.println("{n} {nums[1]}")
    }
}
```

- `ptr[T]` is a C pointer. `ptr[void]` corresponds to `void *`. You can store and pass a pointer in ordinary code. Use `unsafe` for dereferencing, `addr(x)`, `new(T)`, `free(p)` and C functions without `@safe`.
- For GPU and file buffers, `p + n` advances by `n` elements. Use `u64(p)` and `ptr[T](n)` to convert between addresses and integers for alignment. A typed pointer converts to `ptr[void]` automatically. The slice `p[0..n]` lets you iterate over or index the pointed-to memory. You must ensure it is valid for that range.
- `ptr[ptr[T]]` points to a pointer. `ptr[T[N]]` points to an array. `ptr[T][N]` stores an array of pointers. `ptr[T]?` is an optional pointer, while `ptr[T?]` points to an optional.
- `dst.copy_from(src)` uses one `memmove` and returns the number of elements that fit. It works for lists of numbers, vectors and structures made from them. With owned lists, `n := xs.copy_from(ys)` is safe. Pass `*xs[2..4]` to a `dst: *list[T]` parameter to write a range.
- `export fun` exposes a named function to C or an engine that loads a shared library with `dlopen`.
- Parameters for `extern` and `export` may be numbers, `bool`, enums and `ptr[T]`. Pass a C string using `temp.cstr(s)`.

**Expected compile error**

```k error
import "std:temp"
import "string.h"

extern fun strlen(s: ptr[u8]) -> u64

fun main() {
    n := strlen(temp.cstr("x"))
}
```

### Inline assembly

Inside `unsafe`, write `asm(a, b, out sum)`. Unmarked names pass values in registers. `out sum` writes to an existing mutable variable. Each quoted line adds an instruction to the same block. The compiler allocates registers and substitutes their names for `{a}`, `{b}` and `{sum}`.

A native ARM64 or AMD64 build with Clang or GCC.

```k run native id=inline-asm-sum requires=A native ARM64 or AMD64 build with Clang or GCC.
import "std:fmt"

fun main() {
    a: u64 = 9
    b: u64 = 4
    sum, diff: u64
    unsafe {
        when build.arch == "arm64" {
            asm(a, b, out sum, out diff) {
                "add {sum}, {a}, {b}"
                "sub {diff}, {a}, {b}"
            }
        } else when build.arch == "amd64" {
            asm(a, b, out sum, out diff) {
                "mov {a}, {sum}"
                "add {b}, {sum}"
                "mov {a}, {diff}"
                "sub {b}, {diff}"
            }
        } else {
            sum = a + b
            diff = a - b
        }
    }
    fmt.println("{sum} {diff}")
}
```

For an ARM64 instruction without operands, write `asm() { "yield" }` inside `unsafe`. Use `when build.arch` or separate `_arm64.k` and `_amd64.k` files for portable packages. Supply a Kontur implementation for WebAssembly.

- An operand can name an integer, a raw pointer, an `f32` or an `f64`. Inputs pass by value. Each `out` gets a register distinct from the inputs. Write it before reading it and on every path leaving the block.
- Enclose operand names in braces. Use `{{` and `}}` for literal braces and write `%` once. The native assembler checks the instructions. AMD64 uses AT&T syntax.
- A block may access memory and change processor flags. You are responsible for valid addresses and preserving the stack and all registers except declared outputs. Control returns to Kontur at the end of the block.
