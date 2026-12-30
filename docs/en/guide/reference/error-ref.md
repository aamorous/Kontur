## Compiler errors

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#error-ref) · [All chapters](../../doc.md)

Each short program below deliberately triggers a compiler diagnostic. Read the source location and message, fix the program and check it again. The browser follows the language of this book. On the command line, choose English with `--lang en` or Russian with `--lang ru`.

<div class="err-list">
<details><summary>a was already moved in b (line 4). To keep using a, b := a.clone() <span>— e01_use_after_move.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: list[int] = {}
    a.push(1)
    b := a
    a.push(2)
    b.push(3)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:5: error: a was already moved in b (line 4). To keep using a, b := a.clone()
        a.push(2)
        ^</pre></div>
</div></details>
<details><summary>a was moved inside the loop without being reassigned before the next iteration <span>— e02_move_in_loop.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun keep(xs: list[int]) {}

fun main() {
    a: list[int] = {}
    for i in 0..3 {
        keep(a)
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:14: error: a was moved inside the loop without being reassigned before the next iteration
            keep(a)
                 ^</pre></div>
</div></details>
<details><summary>s was already moved in keep(...) on line 6, parameter xs: list[int]. To keep using s, pass s.clone() <span>— e03_maybe_moved.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun keep(xs: list[int]) {}

fun main() {
    s: list[int] = {}
    if true {
        keep(s)
    }
    s.push(1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:5: error: s was already moved in keep(...) on line 6, parameter xs: list[int]. To keep using s, pass s.clone()
        s.push(1)
        ^</pre></div>
</div></details>
<details><summary>cannot modify b.items: b is a read-only parameter. Use b: *Box to allow changes <span>— e04_read_param.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Box {
    items: list[int]
}

fun add(b: &amp;Box) {
    b.items.push(1)
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:7: error: cannot modify b.items: b is a read-only parameter. Use b: *Box to allow changes
        b.items.push(1)
          ^</pre></div>
</div></details>
<details><summary>concatenating strings with '+' would allocate implicitly. Use "{a}{b}" or s.push(x) <span>— e05_string_plus.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: string = "a"
    b: string = "b"
    c := a + b
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:12: error: concatenating strings with '+' would allocate implicitly. Use "{a}{b}" or s.push(x)
        c := a + b
               ^</pre></div>
</div></details>
<details><summary>clear_all modifies xs. Pass *xs <span>— e07_need_amp.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun clear_all(xs: *list[int]) {
    xs.clear()
}

fun main() {
    xs: list[int] = {}
    clear_all(xs)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:15: error: clear_all modifies xs. Pass *xs
        clear_all(xs)
                  ^</pre></div>
</div></details>
<details><summary>cannot move part of a value. Use .clone() to copy or .take() to leave an empty value <span>— e08_take_part.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Wire {
    path: list[int]
}

fun main() {
    w: Wire = {}
    p := w.path
    p.push(1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:12: error: cannot move part of a value. Use .clone() to copy or .take() to leave an empty value
        p := w.path
               ^</pre></div>
</div></details>
<details><summary>function sign must return int on every path. Missing return at the end <span>— e09_no_return.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun sign(x: int) -&gt; int {
    if x &gt; 0 {
        return 1
    }
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:5: error: function sign must return int on every path. Missing return at the end
    fun sign(x: int) -&gt; int {
        ^</pre></div>
</div></details>
<details><summary>types differ: int and f32. Convert explicitly with int(x), f32(x), etc. <span>— e10_types.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: int = 1
    b: f32 = 2.5
    c := a + b
    s: string = 5
    nope(1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:12: error: types differ: int and f32. Convert explicitly with int(x), f32(x), etc.
        c := a + b
               ^
example.k:5:17: error: expected string, found int
        s: string = 5
                    ^
example.k:6:5: error: unknown function: nope
        nope(1)
        ^</pre></div>
</div></details>
<details><summary>unhandled result. Match ok/fail with switch, use or, pass the value on, or explicitly discard it with _ = ... <span>— e11_ignored_error.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun save(path: &amp;string) -&gt; void or string {
    if path.len == 0 {
        return fail "empty path"
    }
    return ok
}

fun main() {
    save("a.txt")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:9: error: unhandled result. Match ok/fail with switch, use or, pass the value on, or explicitly discard it with _ = ...
        save("a.txt")
            ^</pre></div>
</div></details>
<details><summary>unhandled result from result. Match ok/fail with switch, use or, pass it on, or explicitly discard it with _ <span>— e12_error_not_checked.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun parse(s: &amp;string) -&gt; int or string {
    return ok 1
}

fun twice(s: &amp;string) -&gt; int {
    result := parse(s)
    return 2
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:20: error: unhandled result from result. Match ok/fail with switch, use or, pass it on, or explicitly discard it with _
        result := parse(s)
                       ^</pre></div>
</div></details>
<details><summary>expected int or string, found int. Use 'return ok value' for success <span>— e13_return_needs_error.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun parse(s: &amp;string) -&gt; int or string {
    return 1
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:12: error: expected int or string, found int. Use 'return ok value' for success
        return 1
               ^</pre></div>
</div></details>
<details><summary>nil was removed. Use ok value for success, fail error for failure, or none for an empty T? <span>— e14_nil_not_a_value.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun parse(s: &amp;string) -&gt; int or string {
    return nil
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:12: error: nil was removed. Use ok value for success, fail error for failure, or none for an empty T?
        return nil
               ^</pre></div>
</div></details>
<details><summary>none requires an optional type T?, expected int <span>— e15_none_nil.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    x: int = none
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:14: error: none requires an optional type T?, expected int
        x: int = none
                 ^
example.k:2:14: error: expected int, found int?
        x: int = none
                 ^</pre></div>
</div></details>
<details><summary>try was removed. Use value := f()? in a function returning T or E <span>— e16_no_try.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun positive(x: int) -&gt; bool or string {
    return ok (x &gt; 0)
}

fun check(x: int) -&gt; bool or string {
    a := try positive(x)
    return ok a
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:10: error: try was removed. Use value := f()? in a function returning T or E
        a := try positive(x)
             ^</pre></div>
</div></details>
<details><summary>v would borrow a value released at the end of this statement. Copy it with string(make()).clone() <span>— e17_view_of_temp.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun make() -&gt; string {
    s: string = "абв"
    s.push("where")
    return s
}

fun main() {
    v := &amp;string(make())          // borrowed string
    fmt.print("{}\n", v)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:10:17: error: v would borrow a value released at the end of this statement. Copy it with string(make()).clone()
        v := &amp;string(make())          // borrowed string
                    ^</pre></div>
</div></details>
<details><summary>cannot modify xs during iteration over xs (line 8). Adding, removing or replacing elements can invalidate the current element. Apply changes after the loop <span>— e18_change_while_walking.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Item {
    name: string
}

fun main() {
    xs: list[Item] = {}
    xs.push({name: "a"})
    for x in *xs {
        xs.push({name: "b"})
        x.name.push("!")
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:9: error: cannot modify xs during iteration over xs (line 8). Adding, removing or replacing elements can invalidate the current element. Apply changes after the loop
            xs.push({name: "b"})
            ^</pre></div>
</div></details>
<details><summary>s changes, but v (line 5) borrows it and is used again on line 7. Copy it with v := string(s).clone() or finish using v first <span>— e21_view_then_change.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    s: string = "схема"
    v := &amp;string(s)               // borrow s without copying
    s.push(" 1")
    fmt.print("{}\n", v)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:5: error: s changes, but v (line 5) borrows it and is used again on line 7. Copy it with v := string(s).clone() or finish using v first
        s.push(" 1")
        ^</pre></div>
</div></details>
<details><summary>s changes, but v (line 5) borrows it and is used again on line 7. Copy it with v := string(s).clone() or finish using v first <span>— e22_view_in_loop.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    s: string = "схема"
    v := &amp;string(s)               // borrow s without copying
    for i in 0..3 {
        fmt.print("{}\n", v)
        s.push("!")
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:9: error: s changes, but v (line 5) borrows it and is used again on line 7. Copy it with v := string(s).clone() or finish using v first
            s.push("!")
            ^</pre></div>
</div></details>
<details><summary>temp changes, but t (line 6) borrows it and is used again on line 8. Copy it with t := "{one}".clone() or finish using t first <span>— e25_temp_reset.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"
import "std:temp"

fun main() {
    one := 1
    t := &amp;"{one}"
    temp.reset()
    fmt.print("{}\n", t)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:15: error: temp changes, but t (line 6) borrows it and is used again on line 8. Copy it with t := "{one}".clone() or finish using t first
        temp.reset()
                  ^</pre></div>
</div></details>
<details><summary>v outlives the value s it borrows. Copy it with s.clone() <span>— e26_view_outlives.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    v := &amp;string("a")
    {
        s: string = "b"
        s.push("c")
        v = s
    }
    fmt.print("{}\n", v)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:13: error: v outlives the value s it borrows. Copy it with s.clone()
            v = s
                ^</pre></div>
</div></details>
<details><summary>changing xs[...].name during iteration over xs (line 10). Modify the current element for x in *xs { x.name = ... } or apply changes after the loop <span>— e28_walk_read_change_element.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

struct Item {
    name: string
}

fun main() {
    xs: list[Item] = {}
    xs.push({name: "a"})
    for x in &amp;xs {
        xs[0].name = "b"
        fmt.print("{}\n", x.name)
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:11:25: error: changing xs[...].name during iteration over xs (line 10). Modify the current element for x in *xs { x.name = ... } or apply changes after the loop
            xs[0].name = "b"
                            ^</pre></div>
</div></details>
<details><summary>s changes, but v (line 5) borrows it and is used again on line 8. Copy it with v := string(s).clone() or finish using v first <span>— e31_defer_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    s: string = "схема"
    v := &amp;string(s)               // borrow s without copying
    defer fmt.print("{}\n", v)
    s.push(" 1")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:5: error: s changes, but v (line 5) borrows it and is used again on line 8. Copy it with v := string(s).clone() or finish using v first
        s.push(" 1")
        ^</pre></div>
</div></details>
<details><summary>division by zero <span>— e32_div_zero_const.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

const ZERO = 0

fun main() {
    x: int = 10
    fmt.print("{}\n", x % 0)
    x /= ZERO
    x %= 3 - 3
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:25: error: division by zero
        fmt.print("{}\n", x % 0)
                            ^
example.k:8:5: error: division by zero
        x /= ZERO
        ^
example.k:9:5: error: division by zero
        x %= 3 - 3
        ^</pre></div>
</div></details>
<details><summary>constant evaluation: variable value unknown at compile time (started at example.k:3) <span>— e34_array_size.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    n: int = 4
    xs: int[n * 2] = {}
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:13: error: constant evaluation: variable value unknown at compile time (started at example.k:3)
        xs: int[n * 2] = {}
                ^</pre></div>
</div></details>
<details><summary>expected a type, found a number <span>— e35_size_not_type.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[2 * 3] = {}
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:16: error: expected a type, found a number
        xs: list[2 * 3] = {}
                   ^</pre></div>
</div></details>
<details><summary>unknown name: m. Did you mean n? <span>— e36_format_name.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    n := 1
    fmt.println("{m}")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:19: error: unknown name: m. Did you mean n?
        fmt.println("{m}")
                      ^</pre></div>
</div></details>
<details><summary>unmatched '{' in format string. Escape it with '{{' <span>— e38_format_open.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    fmt.println("a { b")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:17: error: unmatched '{' in format string. Escape it with '{{'
        fmt.println("a { b")
                    ^</pre></div>
</div></details>
<details><summary>s changes, but w (line 5) borrows it and is used again on line 7. Copy it with w := s[0..10].clone() or finish using w first <span>— e39_slice_then_change.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    s: string = "diagram 1"
    w := &amp;s[0..10]             // the slice borrows its source
    s.push("!")
    fmt.println("{w}")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:5: error: s changes, but w (line 5) borrows it and is used again on line 7. Copy it with w := s[0..10].clone() or finish using w first
        s.push("!")
        ^</pre></div>
</div></details>
<details><summary>'п' (code point 1087) does not fit in u8. It takes several UTF-8 bytes. Compare with a decoded int or with the string "п" <span>— e40_char_in_u8.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    s: string = "пуск"
    fmt.println("{s[0] == 'п'}")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:27: error: 'п' (code point 1087) does not fit in u8. It takes several UTF-8 bytes. Compare with a decoded int or with the string "п"
        fmt.println("{s[0] == 'п'}")
                              ^</pre></div>
</div></details>
<details><summary>256 does not fit in u8 <span>— e41_literal_fits.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    b: u8 = 256
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:13: error: 256 does not fit in u8
        b: u8 = 256
                ^</pre></div>
</div></details>
<details><summary>call to C function strlen (use @safe extern fun if it is safe) requires unsafe { ... } because the compiler cannot verify memory safety here <span>— e46_c_needs_unsafe.k</span></summary><div class="inner">
<div class="box note"><div class="h">Native environment</div><pre>Requires the native string.h import to check the unsafe restriction.</pre></div>
<div class="code"><pre class="k">import "string.h"
import "std:temp"

extern fun strlen(s: ptr[u8]) -&gt; u64

fun main() {
    n := strlen(temp.cstr("abc"))
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:16: error: call to C function strlen (use @safe extern fun if it is safe) requires unsafe { ... } because the compiler cannot verify memory safety here
        n := strlen(temp.cstr("abc"))
                   ^</pre></div>
</div></details>
<details><summary>p[i] accesses memory through a pointer requires unsafe { ... } because the compiler cannot verify memory safety here <span>— e47_ptr_needs_unsafe.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun first(p: ptr[u8]) -&gt; u8 {
    return p[0]
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:13: error: p[i] accesses memory through a pointer requires unsafe { ... } because the compiler cannot verify memory safety here
        return p[0]
                ^</pre></div>
</div></details>
<details><summary>a C function takes numbers, bool, enums or ptr[T], got &amp;string. Use temp.cstr(s) for a C string <span>— e48_extern_string.k</span></summary><div class="inner">
<div class="code"><pre class="k">extern fun puts(s: &amp;string) -&gt; i32

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:17: error: a C function takes numbers, bool, enums or ptr[T], got &amp;string. Use temp.cstr(s) for a C string
    extern fun puts(s: &amp;string) -&gt; i32
                    ^</pre></div>
</div></details>
<details><summary>addr(x) requires unsafe { ... } because the compiler cannot verify memory safety here <span>— e49_addr_needs_unsafe.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    x: int = 1
    p := addr(x)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:14: error: addr(x) requires unsafe { ... } because the compiler cannot verify memory safety here
        p := addr(x)
                 ^</pre></div>
</div></details>
<details><summary>total[T = Line]: unknown function: area <span>— e50_generic_missing_proc.k</span></summary><div class="inner">
<p>The compiler checks the body of a generic function with the actual type argument. The diagnostic points first to the call site, then to the generic body.</p>
<div class="code"><pre class="k">struct Line {
    len: f64
}

fun total[T](xs: &amp;list[T]) -&gt; f64 {
    t := 0.0
    for x in &amp;xs {
        t += area(x)
    }
    return t
}

fun main() {
    ls: list[Line] = {}
    x := total(&amp;ls)
    _ = x
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:10: error: total[T = Line]: unknown function: area
        x := total(&amp;ls)
             ^
  see: example.k:8:14
            t += area(x)
                 ^</pre></div>
</div></details>
<details><summary>max[T = P]: P only supports == and != <span>— e51_generic_body.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct P {
    x: int
}

fun max[T](a: &amp;T, b: &amp;T) -&gt; T {
    return a &gt; b ? a : b
}

fun main() {
    a: P = {x: 1}
    b: P = {x: 2}
    m := max(a, b)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:10: error: max[T = P]: P only supports == and !=
        m := max(a, b)
             ^
  see: example.k:6:14
        return a &gt; b ? a : b
                 ^</pre></div>
</div></details>
<details><summary>a declaration starts with a keyword: fun area ... <span>— e52_no_inter.k</span></summary><div class="inner">
<p>Use overloads for different types or constrain a generic parameter with [T: has area].</p>
<div class="code"><pre class="k">Shape inter {
    area fun(s: &amp;Self) f64
}

fun total[T: Shape](xs: &amp;list[T]) -&gt; f64 {
    return 0
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:5: error: a declaration starts with a keyword: fun area ...
        area fun(s: &amp;Self) f64
        ^
example.k:1:7: error: inter is unsupported. Use a generic function for a body checked per type, overloads for distinct implementations or a union for alternative values
    Shape inter {
          ^
example.k:5:14: error: specify the requirement after 'T:', as in [T: has area] for a field or a function area(x: T). The body is checked for each type
    fun total[T: Shape](xs: &amp;list[T]) -&gt; f64 {
                 ^</pre></div>
</div></details>
<details><summary>Stack is generic. Supply a type, as in Stack[Type] <span>— e53_generic_needs_args.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Stack[T] {
    items: list[T]
}

fun main() {
    s: Stack = {}
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:8: error: Stack is generic. Supply a type, as in Stack[Type]
        s: Stack = {}
           ^</pre></div>
</div></details>
<details><summary>switch over U is missing case B. Add it, use default or opt into part switch <span>— e54_union_missing_case.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct A {
    x: int
}
struct B {
    y: int
}
union U {
    A
    B
}

fun f(u: &amp;U) -&gt; int {
    switch v in u {
    case A:
        return v.x
    }
    return 0
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:13:5: error: switch over U is missing case B. Add it, use default or opt into part switch
        switch v in u {
        ^</pre></div>
</div></details>
<details><summary>changing s in a case reading its variant (line 17) could invalidate v. Make the change after switch or use switch v in *x <span>— e55_union_change_in_case.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

struct Label {
    text: string
}
struct Rect {
    w: f64
}
union Shape {
    Rect
    Label
}

fun main() {
    s: Shape = Label{text: "a"}
    switch v in s {
    case Label:
        s = Rect{w: 1}
        fmt.println("{v.text}")
    case Rect:
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:18:23: error: changing s in a case reading its variant (line 17) could invalidate v. Make the change after switch or use switch v in *x
            s = Rect{w: 1}
                          ^</pre></div>
</div></details>
<details><summary>expected U, found int <span>— e56_union_wrong_value.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct A {
    x: int
}
struct B {
    y: int
}
union U {
    A
    B
}

fun main() {
    u: U = 5
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:13:12: error: expected U, found int
        u: U = 5
               ^</pre></div>
</div></details>
<details><summary>link is unnecessary. Use import "x.h" to pick up the matching x.c or library automatically, or import "x.c" <span>— e57_link_gone.k</span></summary><div class="inner">
<div class="code"><pre class="k">link "m"

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:1: error: link is unnecessary. Use import "x.h" to pick up the matching x.c or library automatically, or import "x.c"
    link "m"
    ^</pre></div>
</div></details>
<details><summary>expected B_Error, found A_Error <span>— e58_error_union_mismatch.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Bad {}
struct Worse {}
union A_Error {
    Bad
}
union B_Error {
    Worse
}

fun a() -&gt; int or A_Error {
    return ok 1
}

fun b() -&gt; int or B_Error {
    switch result_value in a() {
    case fail:
        err := result_value;

        return fail err

    case ok:
        x := result_value;
        return ok x
    }
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:19:21: error: expected B_Error, found A_Error
            return fail err
                        ^</pre></div>
</div></details>
<details><summary>expected E, found &amp;string <span>— e59_text_error_in_union.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Bad {}
union E {
    Bad
}

fun f() -&gt; int or E {
    return fail "bad data"
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:17: error: expected E, found &amp;string
        return fail "bad data"
                    ^</pre></div>
</div></details>
<details><summary>int! was removed. Use int or string, ok value for success and fail error for failure <span>— e60_no_bang.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun open() -&gt; int! {
    return 1
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:18: error: int! was removed. Use int or string, ok value for success and fail error for failure
    fun open() -&gt; int! {
                     ^</pre></div>
</div></details>
<details><summary>catch was removed. Use switch value in f() { case ok: ... case fail: ... } <span>— e61_no_catch.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun save() -&gt; void or string {
    ok
}

fun main() {
    save() catch {}
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:12: error: catch was removed. Use switch value in f() { case ok: ... case fail: ... }
        save() catch {}
               ^</pre></div>
</div></details>
<details><summary>passing work to a thread accesses (via bump) global variable counter (line 6). To avoid a data race, pass the value as an argument and return the result <span>— e62_thread_global.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:thread"

counter: int = 0

fun bump(n: int) -&gt; int {
    counter += n
    return counter
}

fun work(n: int) -&gt; int {
    return bump(n) * 2
}

fun main() {
    j := thread work(1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:10: error: passing work to a thread accesses (via bump) global variable counter (line 6). To avoid a data race, pass the value as an argument and return the result
        j := thread work(1)
             ^</pre></div>
</div></details>
<details><summary>passing sum to a thread: pass list[int] by value to transfer ownership and avoid sharing it across threads. Use xs: list[int] <span>— e63_thread_shared_list.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:thread"

fun sum(xs: &amp;list[int]) -&gt; int {
    return xs.len
}

fun main() {
    xs: list[int] = {}
    j := thread sum(&amp;xs)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:9: error: passing sum to a thread: pass list[int] by value to transfer ownership and avoid sharing it across threads. Use xs: list[int]
    fun sum(xs: &amp;list[int]) -&gt; int {
            ^</pre></div>
</div></details>
<details><summary>passing size to a thread: &amp;string borrows memory from another owner (borrowed view &amp;string) <span>— e64_thread_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:thread"

fun size(s: &amp;string) -&gt; int {
    return s.len
}

fun main() {
    s: string = "пуск"
    j := thread size(&amp;s)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:10: error: passing size to a thread: &amp;string borrows memory from another owner (borrowed view &amp;string)
        j := thread size(&amp;s)
             ^</pre></div>
</div></details>
<details><summary>passing grow to a thread: a * parameter would allow concurrent mutation. Pass T by value and return from wait() <span>— e65_thread_mut.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:thread"

fun grow(xs: *list[int]) {
    xs.push(1)
}

fun main() {
    xs: list[int] = {}
    j := thread grow(*xs)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:10: error: passing grow to a thread: a * parameter would allow concurrent mutation. Pass T by value and return from wait()
    fun grow(xs: *list[int]) {
             ^</pre></div>
</div></details>
<details><summary>cannot copy list[thread[int]] because it contains a thread that can only be joined once <span>— e66_thread_clone.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:thread"

fun one() -&gt; int {
    return 1
}

fun main() {
    ts: list[thread[int]] = {}
    ts.push(thread one())
    copy := ts.clone()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:10:21: error: cannot copy list[thread[int]] because it contains a thread that can only be joined once
        copy := ts.clone()
                        ^</pre></div>
</div></details>
<details><summary>use '= expression' or '{ return ... }' for a function body <span>— e67_no_arrow.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun twice(x: int) -&gt; int =&gt; x * 2

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:26: error: use '= expression' or '{ return ... }' for a function body
    fun twice(x: int) -&gt; int =&gt; x * 2
                             ^</pre></div>
</div></details>
<details><summary>fmt is not imported. Add import "std:fmt" <span>— e68_not_imported.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    fmt.println("hello")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:5: error: fmt is not imported. Add import "std:fmt"
        fmt.println("hello")
        ^</pre></div>
</div></details>
<details><summary>use the std prefix, as in import "std:fmt" <span>— e69_std_needs_prefix.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "fmt"

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:1: error: use the std prefix, as in import "std:fmt"
    import "fmt"
    ^</pre></div>
</div></details>
<details><summary>the result of work (int) would be lost. Use h := task work(...) and call h.wait() <span>— e70_task_result.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun work(x: int) -&gt; int {
    return x
}

fun main() {
    task work(1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:5: error: the result of work (int) would be lost. Use h := task work(...) and call h.wait()
        task work(1)
        ^</pre></div>
</div></details>
<details><summary>use task f(x) to start a task <span>— e71_no_go.k</span></summary><div class="inner">
<p>Start a task with the task keyword. There is no go keyword.</p>
<div class="code"><pre class="k">fun f() {}

fun main() {
    go f()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:5: error: use task f(x) to start a task
        go f()
        ^</pre></div>
</div></details>
<details><summary>passing work to a task accesses global variable seen (line 4). To avoid a data race, pass the value as an argument and return the result <span>— e72_task_global.k</span></summary><div class="inner">
<div class="code"><pre class="k">seen: int = 0

fun work(x: int) {
    seen = x
}

fun main() {
    task work(1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:5: error: passing work to a task accesses global variable seen (line 4). To avoid a data race, pass the value as an argument and return the result
        task work(1)
        ^</pre></div>
</div></details>
<details><summary>task.channel was removed. Use chan[T](n) for a channel with capacity n <span>— e73_channel_type.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    ch := task.channel(4)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:16: error: task.channel was removed. Use chan[T](n) for a channel with capacity n
        ch := task.channel(4)
                   ^</pre></div>
</div></details>
<details><summary>select sends a variable only if its case is chosen. Save the temporary to x before case ch.send(x) <span>— e74_select_send_temp.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun name() -&gt; string {
    return "x"
}

fun main() {
    ch := chan[string](1)
    select {
    case ch.send(name()):
    default:
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:22: error: select sends a variable only if its case is chosen. Save the temporary to x before case ch.send(x)
        case ch.send(name()):
                         ^</pre></div>
</div></details>
<details><summary>select expects a channel operation such as x := ch.recv() or ch.send(v) <span>— e75_select_not_channel.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {}
    select {
    case x := xs.pop():
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:21: error: select expects a channel operation such as x := ch.recv() or ch.send(v)
        case x := xs.pop():
                        ^</pre></div>
</div></details>
<details><summary>m changes, but v (line 6) borrows it and is used again on line 8. Copy it with v := string(m["a"]).clone() or finish using v first <span>— e77_map_view_then_put.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    m: map[string, string] = {}
    m["a"] = "one"
    v := &amp;string(m["a"])
    m["b"] = "two"
    fmt.println("{v}")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:19: error: m changes, but v (line 6) borrows it and is used again on line 8. Copy it with v := string(m["a"]).clone() or finish using v first
        m["b"] = "two"
                      ^
example.k:7:19: error: m[...] changes, but v (line 6) borrows it and is used again on line 8. Copy it with v := string(m["a"]).clone() or finish using v first
        m["b"] = "two"
                      ^</pre></div>
</div></details>
<details><summary>get borrows its result and list[int] owns memory. Use if v := &amp;m.get(k) { ... }, m.get(k)?.field or copy it with m[k].clone() (use m.remove(k) to take the value) <span>— e78_map_get_owning.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, list[int]] = {}
    s := m.get(1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:15: error: get borrows its result and list[int] owns memory. Use if v := &amp;m.get(k) { ... }, m.get(k)?.field or copy it with m[k].clone() (use m.remove(k) to take the value)
        s := m.get(1)
                  ^</pre></div>
</div></details>
<details><summary>changing m during iteration over m (line 4) could reallocate the map. Collect changes and apply them after the loop (for the same key use for k, &amp;v in m) <span>— e79_map_change_in_loop.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[string, int] = {}
    m["a"] = 1
    for k, v in &amp;m {
        m["b"] = v
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:19: error: changing m during iteration over m (line 4) could reallocate the map. Collect changes and apply them after the loop (for the same key use for k, &amp;v in m)
            m["b"] = v
                      ^
example.k:5:19: error: changing m[...] during iteration over m (line 4) could reallocate the map. Collect changes and apply them after the loop (for the same key use for k, &amp;v in m)
            m["b"] = v
                      ^</pre></div>
</div></details>
<details><summary>new(T) requires unsafe { ... } because the compiler cannot verify memory safety here <span>— e80_new_needs_unsafe.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Node {
    v: int
}

fun main() {
    p := new(Node)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:13: error: new(T) requires unsafe { ... } because the compiler cannot verify memory safety here
        p := new(Node)
                ^</pre></div>
</div></details>
<details><summary>{x:.2} specifies decimal places for a float, got int <span>— e81_format_spec_type.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    n := 5
    f := 2.5
    fmt.println("{n:.2} {f:x}")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:19: error: {x:.2} specifies decimal places for a float, got int
        fmt.println("{n:.2} {f:x}")
                      ^
example.k:6:26: error: {x:x} requires an integer, got f64
        fmt.println("{n:.2} {f:x}")
                             ^</pre></div>
</div></details>
<details><summary>@test requires a parameterless function returning void or void or string, as in @test fun sum() { ... } <span>— e82_test_signature.k</span></summary><div class="inner">
<p>@test: no parameters, nothing or an error returned.</p>
<div class="code"><pre class="k">@test fun sum(a: int) -&gt; int {
    return a
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:11: error: @test requires a parameterless function returning void or void or string, as in @test fun sum() { ... }
    @test fun sum(a: int) -&gt; int {
              ^
example.k:1:1: error: missing main function
    @test fun sum(a: int) -&gt; int {
    ^</pre></div>
</div></details>
<details><summary>void cannot be one of multiple return values <span>— e83_results_no_brackets.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun invalid() -&gt; (int, void) or string {
    return fail "a tuple cannot contain a void value"
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:24: error: void cannot be one of multiple return values
    fun invalid() -&gt; (int, void) or string {
                           ^</pre></div>
</div></details>
<details><summary>the built-in type error was removed. Use T or E for a result, string for a text error and fail value to return an error <span>— e84_error_type_is_err.k</span></summary><div class="inner">
<p>Errors are ordinary values on the right of or. The special err and error types were removed.</p>
<div class="code"><pre class="k">fun save(path: &amp;string) -&gt; error {
    return "missing path"
}

fun legacy() -&gt; err {
    return "missing path"
}

fun main() {
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:28: error: the built-in type error was removed. Use T or E for a result, string for a text error and fail value to return an error
    fun save(path: &amp;string) -&gt; error {
                               ^
example.k:5:17: error: the built-in type err was removed. Use T or E for a result, string for a text error and fail value to return an error
    fun legacy() -&gt; err {
                    ^
example.k:2:12: error: expected int, found &amp;string
        return "missing path"
               ^
example.k:6:12: error: expected int, found &amp;string
        return "missing path"
               ^</pre></div>
</div></details>
<details><summary>p is modified while e borrows it (line 8). Inserting or removing elements could invalidate e. Move the change after if (you can modify it through e) <span>— e85_pool_changed_while_held.k</span></summary><div class="inner">
<p>While e borrows a pool entry, adding another entry could reallocate the storage and leave e pointing to stale memory.</p>
<div class="code"><pre class="k">struct E {
    hp: int
}

fun main() {
    p: pool[E] = {}
    h := p.add({hp: 1})
    if e := *p.get(h) {
        p.add({hp: 2})
        e.hp = 0
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:9: error: p is modified while e borrows it (line 8). Inserting or removing elements could invalidate e. Move the change after if (you can modify it through e)
            p.add({hp: 2})
            ^</pre></div>
</div></details>
<details><summary>expected a handle[B] handle, got handle[A] <span>— e86_pool_wrong_handle.k</span></summary><div class="inner">
<p>A pool handle is specific to the pool's element type.</p>
<div class="code"><pre class="k">struct A {
    x: int
}
struct B {
    y: int
}

fun main() {
    as: pool[A] = {}
    bs: pool[B] = {}
    h := as.add({x: 1})
    _ = bs.has(h)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:16: error: expected a handle[B] handle, got handle[A]
        _ = bs.has(h)
                   ^</pre></div>
</div></details>
<details><summary>json.encode, field m: JSON keys must be strings. Expected map[string, V], got map[int, bool] <span>— e87_json_types.k</span></summary><div class="inner">
<p>JSON supports numbers, booleans, strings, enums, structs, lists, arrays, map[string, V] and T?. Keys must be strings. Pass *x to decode into x.</p>
<div class="code"><pre class="k">import "std:json"

struct A {
    m: map[int, bool]
}

fun main() {
    a: A = {}
    _ = json.encode(a)
    s := &amp;"{}"
    e := json.decode(s, a)
    _ = e
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:21: error: json.encode, field m: JSON keys must be strings. Expected map[string, V], got map[int, bool]
        _ = json.encode(a)
                        ^
example.k:10:11: error: format string has 1 placeholders but got 0 values
        s := &amp;"{}"
              ^
example.k:11:25: error: json.decode modifies x. Use json.decode(text, *x)
        e := json.decode(s, a)
                            ^</pre></div>
</div></details>
<details><summary>set[Button] expects Button or a set of the same type, got Mode <span>— e88_set_vec_errors.k</span></summary><div class="inner">
<p>Set and vector type errors are caught at compile time.</p>
<div class="code"><pre class="k">enum Button {
    Left
    Jump
}
enum Mode {
    A
    B
}

fun main() {
    s: set[Button] = {}
    s += Mode.A
    v := vec2{1, 2}
    w := vec3{1, 2, 3}
    x := v + w
    y := v.xyz
    z := v + 1.0
    _ = x
    _ = y
    _ = z
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:5: error: set[Button] expects Button or a set of the same type, got Mode
        s += Mode.A
        ^
example.k:15:12: error: vec2 expects vec2 or f32, got vec2 and vec3
        x := v + w
               ^
example.k:16:12: error: vec2 has no component xyz. Available axes: xy
        y := v.xyz
               ^
example.k:17:12: error: add another vector, as in v + vec2{...}
        z := v + 1.0
               ^</pre></div>
</div></details>
<details><summary>unknown tag jsno. Did you mean json? <span>— e89_tag_syntax.k</span></summary><div class="inner">
<p>The compiler checks the allowed tag keys and validates each value.</p>
<div class="code"><pre class="k">struct Bad {
    a: int `jsno:"a"`
    b: int `json:"b,omitzero"`
    c: int `json:c`
    d: int `json:"d"` `json:"e"`
    f: int `pg:"a,b"`
    g: int `yaml:"g"`
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:12: error: unknown tag jsno. Did you mean json?
        a: int `jsno:"a"`
               ^
example.k:3:12: error: unknown json option 'omitzero'. Use a name, omitempty or "-"
        b: int `json:"b,omitzero"`
               ^
example.k:4:12: error: expected a key:"value" tag, found 'json:c'. Example: json:"name"
        c: int `json:c`
               ^
example.k:5:23: error: this field already has a json tag
        d: int `json:"d"` `json:"e"`
                          ^
example.k:6:12: error: unknown tag pg. Supported tag: json
        f: int `pg:"a,b"`
               ^
example.k:7:12: error: unknown tag yaml. Supported tag: json
        g: int `yaml:"g"`
               ^</pre></div>
</div></details>
<details><summary>field kind: omitempty supports numbers, bool, string, list, map, set and T?. Type Kind has no empty value <span>— e90_tag_check.k</span></summary><div class="inner">
<p>The compiler checks tag compatibility with field types and suggests corrections for misspellings.</p>
<div class="code"><pre class="k">enum Kind {
    A
    B
}
struct Player {
    kind: Kind  `json:",omitempty"`
    hp: int     `json:"name"`
    name: string
}

fun main() {
    playr: Player = {}
    _ = player
    p: Plyer = {}
    n: itn = 0
    _ = playr.hpp
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:17: error: field kind: omitempty supports numbers, bool, string, list, map, set and T?. Type Kind has no empty value
        kind: Kind  `json:",omitempty"`
                    ^
example.k:8:5: error: hp and name share the JSON name 'name'
        name: string
        ^
example.k:13:9: error: unknown name: player. Did you mean playr?
        _ = player
            ^
example.k:14:8: error: unknown type Plyer. Did you mean Player?
        p: Plyer = {}
           ^
example.k:15:8: error: unknown type itn. Did you mean int?
        n: itn = 0
           ^
example.k:16:15: error: Player has no field hpp. Did you mean hp?
        _ = playr.hpp
                  ^</pre></div>
</div></details>
<details><summary>embed.file("path") expects a quoted path. The file is read at compile time <span>— e92_embed.k</span></summary><div class="inner">
<p>embed.file requires a quoted path to a file available at compile time.</p>
<div class="code"><pre class="k">import "std:embed"

fun main() {
    p := "x.txt"
    _ = embed.file(p)
    _ = embed.dir("x")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:19: error: embed.file("path") expects a quoted path. The file is read at compile time
        _ = embed.file(p)
                      ^
example.k:6:18: error: embed provides file, shader and program. Use embed.file("data.bin") to include bytes or embed.shader(paint) for the target platform
        _ = embed.dir("x")
                     ^</pre></div>
</div></details>
<details><summary>cannot modify other across parallel iterations. Write only to xs[i] (loop variable i), the current x in for x in *xs, or a private reduction such as sum += <span>— e93_parallel_for.k</span></summary><div class="inner">
<p>The compiler rejects parallel loops where iterations could interfere.</p>
<div class="code"><pre class="k">import "std:fmt"

score: int = {}

fun bump() {
    score += 1
}

fun main() {
    xs: list[int] = {}
    for i in 0..10 {
        xs.push(i)
    }
    other := 0
    names: list[string] = {}
    parallel for i in 0..xs.len {
        xs[i] = xs[i + 1]
        other = i
        names.push("x")
        if i == 5 {
            break
        }
        bump()
    }
    sum := 0
    parallel for x in &amp;xs {
        sum += x
        fmt.println("{sum}")
    }
    parallel for i in 0..3 {
        parallel for j in 0..3 {
            _ = j
        }
    }
    for i in 0..3 {
        parallel for j in 0..3 {
            if j == 1 {
                return
            }
        }
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:18:18: error: cannot modify other across parallel iterations. Write only to xs[i] (loop variable i), the current x in for x in *xs, or a private reduction such as sum +=
            other = i
                     ^
example.k:19:9: error: cannot modify names across parallel iterations. Write only to names[i] (loop variable i), the current x in for x in *xs, or a private reduction such as sum +=
            names.push("x")
            ^
example.k:21:13: error: break cannot exit parallel for because its iterations run concurrently. Use continue to skip an iteration
                break
                ^
example.k:17:17: error: xs is modified at [i]. Only read it at [i] during this parallel loop because other workers may modify other elements
            xs[i] = xs[i + 1]
                    ^
example.k:28:23: error: sum is a partial sum inside parallel for. Each worker has a separate part. Read the total after the loop
            fmt.println("{sum}")
                          ^
example.k:31:18: error: nested parallel for: use a regular for in the inner loop. The outer loop already uses the cores
            parallel for j in 0..3 {
                     ^
example.k:38:17: error: cannot return from parallel for because iterations run concurrently
                    return
                    ^
example.k:23:13: error: bump in parallel for accesses mutable global score (line 6). Pass the value as an argument to avoid sharing it across workers
            bump()
                ^</pre></div>
</div></details>
<details><summary>? propagates a string error. The function must return T or string <span>— e94_or_return.k</span></summary><div class="inner">
<p>The enclosing function must be able to return the failure propagated by ?.</p>
<div class="code"><pre class="k">import "std:strings"

fun num(s: &amp;string) -&gt; int or string {
    return strings.parse_int(s)
}

fun two() -&gt; (int, int) or string {
    return ok {1, 2}
}

fun main() {
    n := num("1")?
    _ = n
}

fun total() -&gt; int {
    n := num("2")?
    return n
}

fun pair() -&gt; void or string {
    a := two()?
    _ = a
    return ok
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:18: error: ? propagates a string error. The function must return T or string
        n := num("1")?
                     ^
example.k:17:18: error: ? propagates a string error. The function must return T or string
        n := num("2")?
                     ^
example.k:22:15: error: multiple results. Use a, b := ...
        a := two()?
                  ^</pre></div>
</div></details>
<details><summary>handle the errors from this group with group { ... }? or err := group { ... } <span>— e95_group.k</span></summary><div class="inner">
<p>A group must wait for its tasks. Handle their errors before leaving.</p>
<div class="code"><pre class="k">fun check(n: int) -&gt; void or string {
    return ok
}

fun main() {
    group {
        task check(1)
    }
    for i in 0..3 {
        group {
            task check(i)
            if i == 1 {
                break
            }
            return
        }?
    }
    task check(2)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:5: error: handle the errors from this group with group { ... }? or err := group { ... }
        group {
        ^
example.k:13:17: error: cannot use break to leave a group before its tasks finish
                    break
                    ^
example.k:15:13: error: a group must wait for its tasks. Move return after the group
                return
                ^
example.k:16:10: error: ? propagates a string error. The function must return T or string
            }?
             ^
example.k:18:5: error: task check returns void or string. Handle its error with group { task check(...) }? or save h := task check(...) and call h.wait()
        task check(2)
        ^</pre></div>
</div></details>
<details><summary>str was removed. Use string for an owned string or &amp;string for a borrow <span>— e96_no_str.k</span></summary><div class="inner">
<p>Use string. The old str alias was removed.</p>
<div class="code"><pre class="k">struct Box {
    name: str
}

fun main() {
    _ = str("x")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:11: error: str was removed. Use string for an owned string or &amp;string for a borrow
        name: str
              ^
example.k:6:9: error: str was removed. Use string(x) to borrow or x.clone() to copy
        _ = str("x")
            ^</pre></div>
</div></details>
<details><summary>error(...) was removed. Errors are values. Return fail "message" or fail value <span>— e97_no_error.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

fun open(path: &amp;string) -&gt; int or string {
    return error("missing file {path}")
}

fun main() {
    _ = open("a")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:12: error: error(...) was removed. Errors are values. Return fail "message" or fail value
        return error("missing file {path}")
               ^
example.k:4:17: error: expected int or string, found int. Use 'return ok value' for success
        return error("missing file {path}")
                    ^</pre></div>
</div></details>
<details><summary>cannot call .push on a read-only string (&amp;string or s[a..b]). Make an owned copy or accept a *string parameter <span>— e98_switch_str.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    s := "a"
    switch s {
    case "a":
        s.push("1")
    case "a":
    case 1:
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:11: error: cannot call .push on a read-only string (&amp;string or s[a..b]). Make an owned copy or accept a *string parameter
            s.push("1")
              ^
example.k:6:10: error: duplicate case 'a'
        case "a":
             ^
example.k:7:10: error: case int cannot match a string switch
        case 1:
             ^</pre></div>
</div></details>
<details><summary>cannot call .push on a read-only string (&amp;string or s[a..b]). Make an owned copy or accept a *string parameter <span>— e99_str_readonly.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

fun shout(n: &amp;string) {
    n.push("!")
}

fun main() {
    s := "лес"
    part := s[0..2]
    part.push("ж")
    shout(s)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:7: error: cannot call .push on a read-only string (&amp;string or s[a..b]). Make an owned copy or accept a *string parameter
        n.push("!")
          ^
example.k:10:10: error: cannot call .push on a read-only string (&amp;string or s[a..b]). Make an owned copy or accept a *string parameter
        part.push("ж")
             ^</pre></div>
</div></details>
<details><summary>task.go was removed. Use task f(x), with the function and arguments after task <span>— e100_task_go.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

fun work(n: int) {}

fun main() {
    task.go(work, 1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:10: error: task.go was removed. Use task f(x), with the function and arguments after task
        task.go(work, 1)
             ^</pre></div>
</div></details>
<details><summary>cannot call .push on a read-only string (&amp;string or s[a..b]). Make an owned copy or accept a *string parameter <span>— e101_str_iter_change.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

fun main() {
    s := "лес"
    for c in &amp;s {
        s.push(c)
    }
    for c in *s {}
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:11: error: cannot call .push on a read-only string (&amp;string or s[a..b]). Make an owned copy or accept a *string parameter
            s.push(c)
              ^
example.k:8:5: error: iterate over a string with for c in s. Build a new string to change it
        for c in *s {}
        ^</pre></div>
</div></details>
<details><summary>cannot move part of a value. Use .clone() to copy or .take() to leave an empty value <span>— e102_box.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

struct Node {
    name: string,
    next: box[Node]
}

fun take(n: box[Node]) {}

fun main() {
    a: box[Node] = box(Node{name: "a"})
    n: Node = a
    take(a)
    b := &amp;a.name
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:15: error: cannot move part of a value. Use .clone() to copy or .take() to leave an empty value
        n: Node = a
                  ^
example.k:14:11: error: a was already moved in take(...) on line 13, parameter n: box[Node]. To keep using a, pass a.clone()
        b := &amp;a.name
              ^</pre></div>
</div></details>
<details><summary>expected fun(int) -&gt; int, found fun(int) -&gt; bool <span>— e103_proc_values.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

score := 0

fun bump(x: int) -&gt; int {
    score += x
    return score
}

fun is_big(x: int) -&gt; bool {
    return x &gt; 10
}

fun calc(f: fun(int) -&gt; int, n: int) -&gt; list[int] {
    xs: list[int] = {}
    for i in 0..n {
        xs.push(0)
    }
    parallel for i in 0..n {
        xs[i] = f(i)
    }
    return xs
}

fun main() {
    k := 5
    g := fun(x: int) -&gt; int {
        return x + k
    }
    h: fun(int) -&gt; int = is_big
    xs := calc(bump, 3)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:30:26: error: expected fun(int) -&gt; int, found fun(int) -&gt; bool
        h: fun(int) -&gt; int = is_big
                             ^
example.k:28:20: error: unknown name: k. This lambda can access its parameters and globals. Pass k as a parameter
            return x + k
                       ^
example.k:20:18: error: bump in parallel for accesses mutable global score (line 6). Pass the value as an argument to avoid sharing it across workers
            xs[i] = f(i)
                     ^</pre></div>
</div></details>
<details><summary>task is built in. Remove import "std:task" <span>— e105_task_import.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:task"

fun main() {
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:1: error: task is built in. Remove import "std:task"
    import "std:task"
    ^</pre></div>
</div></details>
<details><summary>expected int[3][2], found int[2][3] <span>— e106_array_2d_shape.k</span></summary><div class="inner">
<p>int[2][3] and int[3][2] are different types.</p>
<div class="code"><pre class="k">fun main() {
    a: int[2][3] = {}
    b: int[3][2] = a
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:20: error: expected int[3][2], found int[2][3]
        b: int[3][2] = a
                       ^</pre></div>
</div></details>
<details><summary>multiply mat3 by mat3, vec3 or f32, got mat3 * vec4 <span>— e107_mat_mul.k</span></summary><div class="inner">
<p>A mat3 multiplies a mat3, vec3 or scalar. A vec4 has the wrong size.</p>
<div class="code"><pre class="k">fun main() {
    m: mat3 = {}
    v := m * vec4{1, 2, 3, 4}
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:12: error: multiply mat3 by mat3, vec3 or f32, got mat3 * vec4
        v := m * vec4{1, 2, 3, 4}
               ^</pre></div>
</div></details>
<details><summary>the result of sq (int) would be lost. Use h := task sq(...) and call h.wait() <span>— e108_task_result_lost.k</span></summary><div class="inner">
<p>Keep the handle with h := task f(x), then retrieve the result with h.wait().</p>
<div class="code"><pre class="k">fun sq(x: int) -&gt; int {
    return x * x
}

fun main() {
    task sq(3)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:5: error: the result of sq (int) would be lost. Use h := task sq(...) and call h.wait()
        task sq(3)
        ^</pre></div>
</div></details>
<details><summary>cannot move b out of the mutex. Use b.clone() to copy or b.take() to leave an empty value <span>— e109_take_from_lock.k</span></summary><div class="inner">
<p>A mutex retains its value. To take it, use .take() to leave an empty value, or make a copy.</p>
<div class="code"><pre class="k">struct Bag {
    items: list[string]
}

fun keep(b: Bag) {
}

fun main() {
    b := mutex[Bag]({})
    lock *b {
        keep(b)
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:11:14: error: cannot move b out of the mutex. Use b.clone() to copy or b.take() to leave an empty value
            keep(b)
                 ^</pre></div>
</div></details>
<details><summary>switch over Dir is missing case Left. Add it, use default or opt into part switch <span>— e110_enum_switch.k</span></summary><div class="inner">
<p>Handle every enum variant, include default or use part switch.</p>
<div class="code"><pre class="k">import "std:fmt"

enum Dir {
    Up
    Down
    Left
}

fun main() {
    d := Dir.Left
    switch d {
    case Dir.Up:
        fmt.println("up")
    case Down:
        fmt.println("down")
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:11:5: error: switch over Dir is missing case Left. Add it, use default or opt into part switch
        switch d {
        ^</pre></div>
</div></details>
<details><summary>types differ: Meters and Seconds. Convert explicitly with int(x), f32(x), etc. <span>— e111_distinct_mix.k</span></summary><div class="inner">
<p>A distinct type keeps meters separate from seconds unless you convert them explicitly.</p>
<div class="code"><pre class="k">distinct Meters: f64
distinct Seconds: f64

fun main() {
    d: Meters = 1
    t: Seconds = 2
    x := d + t
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:12: error: types differ: Meters and Seconds. Convert explicitly with int(x), f32(x), etc.
        x := d + t
               ^</pre></div>
</div></details>
<details><summary>xs changes, but part (line 5) borrows it and is used again on line 7. Copy it with part := xs[1..].clone() or finish using part first <span>— e112_slice_change.k</span></summary><div class="inner">
<p>A list cannot change while a borrowed slice is in use. Pushing could move its storage.</p>
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    xs: list[int] = {1, 2, 3}
    part := &amp;xs[1..]
    xs.push(9)
    fmt.println("{part.len}")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:5: error: xs changes, but part (line 5) borrows it and is used again on line 7. Copy it with part := xs[1..].clone() or finish using part first
        xs.push(9)
        ^</pre></div>
</div></details>
<details><summary>cannot modify part[...]: part is a read-only slice of a borrowed list <span>— e113_slice_readonly.k</span></summary><div class="inner">
<p>A read-only borrow cannot modify the underlying elements.</p>
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {1, 2, 3}
    part := &amp;xs[1..]
    part[0] = 5
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:9: error: cannot modify part[...]: part is a read-only slice of a borrowed list
        part[0] = 5
            ^</pre></div>
</div></details>
<details><summary>..T must be the last parameter <span>— e114_variadic_last.k</span></summary><div class="inner">
<p>Only the final parameter can be variadic (..T).</p>
<div class="code"><pre class="k">fun a(xs: ..int, y: int) {}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:7: error: ..T must be the last parameter
    fun a(xs: ..int, y: int) {}
          ^</pre></div>
</div></details>
<details><summary>xs belongs to arena level and will be released with it. Use xs.clone() for a heap copy <span>— e115_arena_move.k</span></summary><div class="inner">
<p>An arena-backed list cannot outlive its arena.</p>
<div class="code"><pre class="k">fun f() -&gt; list[int] {
    level: arena = {}
    xs: list[int] in level = {}
    xs.push(1)
    return xs
}

fun main() {
    _ = f()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:12: error: xs belongs to arena level and will be released with it. Use xs.clone() for a heap copy
        return xs
               ^</pre></div>
</div></details>
<details><summary>cannot assign an arena because its contents would lose their storage. Use a.reset() to release everything <span>— e116_arena_assign.k</span></summary><div class="inner">
<p>Reassigning the arena would invalidate the memory used by its lists.</p>
<div class="code"><pre class="k">fun main() {
    a: arena = {}
    b: arena = {}
    a = b
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:5: error: cannot assign an arena because its contents would lose their storage. Use a.reset() to release everything
        a = b
        ^</pre></div>
</div></details>
<details><summary>declare arena mem before tiles so it outlives its contents <span>— e117_arena_field_order.k</span></summary><div class="inner">
<p>Declare the arena above its lists so it is released after them.</p>
<div class="code"><pre class="k">struct Level {
    tiles: list[int] in mem
    mem: arena
}

fun main() {
    l: Level = {}
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:25: error: declare arena mem before tiles so it outlives its contents
        tiles: list[int] in mem
                            ^</pre></div>
</div></details>
<details><summary>only the owner can reset an arena. a is borrowed via * and may contain the caller's lists <span>— e118_arena_reset_param.k</span></summary><div class="inner">
<p>The code that declared an arena must release it.</p>
<div class="code"><pre class="k">fun clear(a: *arena) {
    a.reset()
}

fun main() {
    a: arena = {}
    clear(*a)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:5: error: only the owner can reset an arena. a is borrowed via * and may contain the caller's lists
        a.reset()
        ^
example.k:7:11: error: clear: arena a is passed for allocation and modified through a at the same time. Use one access path
        clear(*a)
              ^</pre></div>
</div></details>
<details><summary>build.os cannot be "windos". Valid values: linux, android, windows, macos, ios, web <span>— e119_when_typo.k</span></summary><div class="inner">
<p>An unknown OS name is a compile error because it would never match.</p>
<div class="code"><pre class="k">fun main() {
    when build.os == "windos" {
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:19: error: build.os cannot be "windos". Valid values: linux, android, windows, macos, ios, web
        when build.os == "windos" {
                      ^</pre></div>
</div></details>
<details><summary>when requires a compile-time condition using build.os, build.arch, strings, true, false or == != &amp;&amp; || !. Example: when build.os == "android" { ... } <span>— e120_when_not_const.k</span></summary><div class="inner">
<p>A when condition must be known at compile time. Use if for runtime data.</p>
<div class="code"><pre class="k">fun main() {
    n := 3
    when n &gt; 1 {
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:10: error: when requires a compile-time condition using build.os, build.arch, strings, true, false or == != &amp;&amp; || !. Example: when build.os == "android" { ... }
        when n &gt; 1 {
             ^</pre></div>
</div></details>
<details><summary>partial switch was renamed to part switch x { ... } for intentionally incomplete matches <span>— e121_partial_old.k</span></summary><div class="inner">
<p>Use part switch. The old partial switch spelling is obsolete.</p>
<div class="code"><pre class="k">enum Dir {
    Up
    Down
}

fun main() {
    d := Dir.Up
    partial switch d {
    case Up:
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:5: error: partial switch was renamed to part switch x { ... } for intentionally incomplete matches
        partial switch d {
        ^</pre></div>
</div></details>
<details><summary>thread.run was removed. Use thread f(x), with the function and arguments after thread <span>— e122_thread_run.k</span></summary><div class="inner">
<p>Use thread f(x) like task f(x). The older thread.run(f, x) form is obsolete.</p>
<div class="code"><pre class="k">import "std:thread"

fun work(n: int) -&gt; int {
    return n * 2
}

fun main() {
    t := thread.run(work, 1)
    t.wait()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:17: error: thread.run was removed. Use thread f(x), with the function and arguments after thread
        t := thread.run(work, 1)
                    ^
example.k:9:11: error: unused result of t.wait(...) (int). Use x := t.wait(...) or explicitly discard it with _ = t.wait(...)
        t.wait()
              ^</pre></div>
</div></details>
<details><summary>+% wraps integers, got f64 (use +, - or * for floating point) <span>— e123_wrap_float.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := 1.5
    b := a +% 2.0
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:12: error: +% wraps integers, got f64 (use +, - or * for floating point)
        b := a +% 2.0
               ^</pre></div>
</div></details>
<details><summary>unknown function: min. Did you mean math.min? <span>— e124_no_proc_hint.k</span></summary><div class="inner">
<p>The compiler suggests the imported package containing the function and suppresses the follow-up type error.</p>
<div class="code"><pre class="k">import "std:math"

fun main() {
    best := 1e9
    best = min(best, 2.0)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:12: error: unknown function: min. Did you mean math.min?
        best = min(best, 2.0)
               ^</pre></div>
</div></details>
<details><summary>expected an expression, found [. Write a list with braces, as in xs: list[int] = {1, 2, 3} <span>— e125_list_brackets.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs := [3, 1, 4]
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:11: error: expected an expression, found [. Write a list with braces, as in xs: list[int] = {1, 2, 3}
        xs := [3, 1, 4]
              ^</pre></div>
</div></details>
<details><summary>cannot modify s.hp: s is shared by tasks and threads. Use .clone() for an independent copy or mutex[T] for synchronized writes <span>— e126_shared_change.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Level {
    hp: int
}

fun main() {
    s := shared[Level](Level{hp: 3})
    s.hp = 5
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:7: error: cannot modify s.hp: s is shared by tasks and threads. Use .clone() for an independent copy or mutex[T] for synchronized writes
        s.hp = 5
          ^</pre></div>
</div></details>
<details><summary>cannot move part of a value. Use .clone() to copy or .take() to leave an empty value <span>— e127_shared_take.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Level {
    tiles: list[int]
}

fun main() {
    s := shared[Level](Level{})
    xs := s.tiles
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:13: error: cannot move part of a value. Use .clone() to copy or .take() to leave an empty value
        xs := s.tiles
                ^</pre></div>
</div></details>
<details><summary>shared requires owned values: ptr[int] borrows memory from another owner (raw pointer ptr[int]) <span>— e128_shared_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    s: shared[ptr[int]] = {}
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:8: error: shared requires owned values: ptr[int] borrows memory from another owner (raw pointer ptr[int])
        s: shared[ptr[int]] = {}
           ^</pre></div>
</div></details>
<details><summary>temp changes — tick(...) releases it with temp.reset(), but b (line 21) borrows it and is used again on line 23. Copy it with b := "{x + 1}".clone() or finish using b first <span>— e132_temp_reset_call.k</span></summary><div class="inner">
<p>A call to temp.reset() inside another function also resets temporary storage. Reading a temporary afterward would access released memory. A separate task has its own temporary storage.</p>
<div class="code"><pre class="k">import "std:fmt"
import "std:temp"

fun finish() {
    temp.reset()
}

fun tick() {
    finish()
}

fun worker(n: int) {
    temp.reset()
}

fun main() {
    x := 1
    a := &amp;"{x}"
    task worker(1)
    fmt.println("{a}")
    b := &amp;"{x + 1}"
    tick()
    fmt.println("{b}")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:22:9: error: temp changes — tick(...) releases it with temp.reset(), but b (line 21) borrows it and is used again on line 23. Copy it with b := "{x + 1}".clone() or finish using b first
        tick()
            ^</pre></div>
</div></details>
<details><summary>on_panic runs when the program panics. Use fun on_panic(message: &amp;string) with no return value <span>— e133_on_panic_sig.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun on_panic(code: int) {}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:5: error: on_panic runs when the program panics. Use fun on_panic(message: &amp;string) with no return value
    fun on_panic(code: int) {}
        ^</pre></div>
</div></details>
<details><summary>cannot call .push on a read-only string (&amp;string or s[a..b]). Make an owned copy or accept a *string parameter <span>— e134_get.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

fun use(s: &amp;string) {
}

fun main() {
    names: list[string] = {"fox", "wolf"}
    if n := names.get(0) {
        n.push("es")
    }
    if n := names.get(1) {
        names.push("hedgehog")
        use(n)
    }
    part := &amp;names[0..1]
    if p := *part.get(0) {
        p.push("!")
    }
    groups: list[list[int]] = {}
    g := groups.get(0) or {}
    prices: map[string, int] = {}
    if p := *prices.has("shield") {
        p += 5
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:11: error: cannot call .push on a read-only string (&amp;string or s[a..b]). Make an owned copy or accept a *string parameter
            n.push("es")
              ^
example.k:16:22: error: part is a read-only slice. Use if v := part.get(i)
        if p := *part.get(0) {
                         ^
example.k:20:20: error: get borrows its result and list[int] owns memory. Use if v := &amp;xs.get(i) { ... }, xs.get(i)?.field or copy it with xs[i].clone()
        g := groups.get(0) or {}
                       ^
example.k:22:24: error: if p := *... requires get, as in if p := *xs.get(i), m.get(k) or p.get(h) { ... }
        if p := *prices.has("shield") {
                           ^
example.k:23:9: error: += requires numbers, got bool
            p += 5
            ^
example.k:12:9: error: names changes, but n (line 11) borrows it and is used again on line 13. Copy it with n := names.get(1).clone() or finish using n first
            names.push("hedgehog")
            ^</pre></div>
</div></details>
<details><summary>start with a quoted format string "x = {x}" or pass one value to fmt.println(x) <span>— e135_println_two.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

import "std:fmt"

fun main() {
    a := 1
    fmt.println(a, a)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:16: error: start with a quoted format string "x = {x}" or pass one value to fmt.println(x)
        fmt.println(a, a)
                   ^</pre></div>
</div></details>
<details><summary>'in' is only valid in for. Test membership with held.has(Button.Jump) <span>— e136_set_in.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

enum Button {
    Jump
    Run
}

fun main() {
    held: set[Button] = {}
    ok := Button.Jump in held
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:10:23: error: 'in' is only valid in for. Test membership with held.has(Button.Jump)
        ok := Button.Jump in held
                          ^</pre></div>
</div></details>
<details><summary>cannot modify xs during iteration over xs (line 3). Adding, removing or replacing elements can invalidate the current element. Apply changes after the loop <span>— e137_remove_in_loop.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {1, 2, 3}
    for x in &amp;xs {
        if x == 2 {
            _ = xs.remove(0)
        }
    }
    part := &amp;xs[0..2]
    _ = part.swap_remove(0)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:17: error: cannot modify xs during iteration over xs (line 3). Adding, removing or replacing elements can invalidate the current element. Apply changes after the loop
                _ = xs.remove(0)
                    ^
example.k:9:25: error: part is a read-only slice. Use part.clone() for an owned list
        _ = part.swap_remove(0)
                            ^</pre></div>
</div></details>
<details><summary>? on T?: has returns bool. Specify what to return on none with or return false <span>— e138_or_return_bool.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun find(xs: &amp;list[int], x: int) -&gt; int? {
    for i, v in &amp;xs {
        if v == x {
            return i
        }
    }
    return none
}

fun parse(s: &amp;string) -&gt; int or string {
    return ok 1
}

fun has(xs: &amp;list[int]) -&gt; bool {
    i := find(xs, 3)?
    return i &gt; 0
}

fun positive(s: &amp;string) -&gt; bool {
    n := parse(s)?
    return n &gt; 0
}

fun main() {
    xs: list[int] = {1, 3}
    _ = has(&amp;xs)
    _ = positive("1")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:21: error: ? on T?: has returns bool. Specify what to return on none with or return false
        i := find(xs, 3)?
                        ^
example.k:20:18: error: ? propagates a string error. The function must return T or string
        n := parse(s)?
                     ^</pre></div>
</div></details>
<details><summary>unknown name: gold <span>— e139_text_unknown_name.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"
import "std:temp"

fun main() {
    hp := 5
    a := &amp;"hp {hp}, gold {gold}"     // hp exists, so this is interpolation. gold is missing.
    b := &amp;"wolves: {hp}"
    temp.reset()
    fmt.println(b)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:27: error: unknown name: gold
        a := &amp;"hp {hp}, gold {gold}"     // hp exists, so this is interpolation. gold is missing.
                              ^
example.k:8:15: error: temp changes, but b (line 7) borrows it and is used again on line 9. Copy it with b := "wolves: {hp}".clone() or finish using b first
        temp.reset()
                  ^</pre></div>
</div></details>
<details><summary>strings have no lines. Import "std:strings" for s.lines(), s.split(","), s.trim(), etc. <span>— e140_str_method_no_import.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    for l in &amp;"a\nb".lines() {
        fmt.println(l)
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:22: error: strings have no lines. Import "std:strings" for s.lines(), s.split(","), s.trim(), etc.
        for l in &amp;"a\nb".lines() {
                         ^
example.k:4:27: error: expected a list, array, map, pool, set, string, range, enum or call returning T? (for x in it.next() until none), got int
        for l in &amp;"a\nb".lines() {
                              ^</pre></div>
</div></details>
<details><summary>@align(N) expects a power of two up to 4096, got 48 <span>— e141_align_not_pow2.k</span></summary><div class="inner">
<p>@align(N) requires a power of two.</p>
<div class="code"><pre class="k">struct S {
    @align(48) x: int
}

fun main() {
    s: S = {}
    _ = s
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:12: error: @align(N) expects a power of two up to 4096, got 48
        @align(48) x: int
               ^</pre></div>
</div></details>
<details><summary>ps[...] is a soa list element whose fields live in separate arrays. Modify fields directly (ps[...].x = ...) or pass the list and index <span>— e142_soa_place.k</span></summary><div class="inner">
<p>An soa list element has no single address. Borrow individual fields instead of &amp;ps[i].</p>
<div class="code"><pre class="k">struct Particle {
    pos: vec2
    life: f32
}

fun hit(p: *Particle) {
    p.life -= 1
}

fun main() {
    ps: soa list[Particle] = {}
    ps.push({life: 1})
    hit(*ps[0])
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:13:12: error: ps[...] is a soa list element whose fields live in separate arrays. Modify fields directly (ps[...].x = ...) or pass the list and index
        hit(*ps[0])
               ^</pre></div>
</div></details>
<details><summary>soa list[Named] requires fields without owned storage (numbers, bool, vec, enums or arrays). Named contains a string or list. Use list[Named] <span>— e143_soa_owning.k</span></summary><div class="inner">
<p>The fields of T in soa list[T] must not own memory.</p>
<div class="code"><pre class="k">struct Named {
    name: string
    hp: int
}

fun main() {
    xs: soa list[Named] = {}
    _ = xs.len
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:9: error: soa list[Named] requires fields without owned storage (numbers, bool, vec, enums or arrays). Named contains a string or list. Use list[Named]
        xs: soa list[Named] = {}
            ^</pre></div>
</div></details>
<details><summary>proc was renamed to fun. Use fun name(...) { } or run kontur fmt <span>— e144_proc_is_fun.k</span></summary><div class="inner">
<div class="code"><pre class="k">proc add(a: int, b: int) -&gt; int { return a + b }</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:1: error: proc was renamed to fun. Use fun name(...) { } or run kontur fmt
    proc add(a: int, b: int) -&gt; int { return a + b }
    ^</pre></div>
</div></details>
<details><summary>place pub before a declaration, as in pub fun name(...), pub struct Name {...} or pub x: int <span>— e145_pub_place.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Rect {
    w pub: f64
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:7: error: place pub before a declaration, as in pub fun name(...), pub struct Name {...} or pub x: int
        w pub: f64
          ^
example.k:2:10: error: expected fun, struct, enum, union, const, a variable or a field after the visibility modifier
        w pub: f64
             ^</pre></div>
</div></details>
<details><summary>Dir has no variant 5. There are 2 variants numbered 0 through 1 <span>— e146_enum_const_out_of_range.k</span></summary><div class="inner">
<div class="code"><pre class="k">enum Dir {
    Up
    Down
}

fun main() {
    d := Dir(5)
    _ = d
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:14: error: Dir has no variant 5. There are 2 variants numbered 0 through 1
        d := Dir(5)
                 ^</pre></div>
</div></details>
<details><summary>defer reads xs at the end of the block, but it was moved on line 10. Move a copy with xs.clone() or keep the value alive until defer runs <span>— e147_defer_moved.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun keep(x: list[int]) -&gt; int {
    return x.len
}

fun main() {
    xs: list[int] = {1, 2}
    defer fmt.println("{xs.len}")
    n := keep(xs)
    fmt.println("{n}")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:5: error: defer reads xs at the end of the block, but it was moved on line 10. Move a copy with xs.clone() or keep the value alive until defer runs
        defer fmt.println("{xs.len}")
        ^</pre></div>
</div></details>
<details><summary>three-part loops are unsupported. Use for i in 0..n for 0 through n-1, a..=b to include b, for x in xs for values, or for i, x in xs for indices and values <span>— e148_c_for.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    t := 0
    for i := 0;
    i &lt; 10;
    i += 2 {
        t += i
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:9: error: three-part loops are unsupported. Use for i in 0..n for 0 through n-1, a..=b to include b, for x in xs for values, or for i, x in xs for indices and values
        for i := 0;
            ^</pre></div>
</div></details>
<details><summary>use == for comparison in if, as in if x == 5 { }. A single = assigns a value <span>— e149_if_assign.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    x := 1
    if x = 5 {
        x += 1
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:10: error: use == for comparison in if, as in if x == 5 { }. A single = assigns a value
        if x = 5 {
             ^</pre></div>
</div></details>
<details><summary>errdefer runs on an error return from T or E, but count has no error result. Use defer to run on every exit <span>— e150_errdefer_no_err.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun count() -&gt; int {
    errdefer count_failed()
    return 1
}

fun count_failed() {
}

fun main() {
    _ = count()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:5: error: errdefer runs on an error return from T or E, but count has no error result. Use defer to run on every exit
        errdefer count_failed()
        ^</pre></div>
</div></details>
<details><summary>cannot copy Lock because Lock has a custom @drop (release) and must be released once. Move or borrow it with &amp; <span>— e151_drop_clone.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Lock {
    id: int
}

@drop
fun release(l: *Lock) {
    l.id = 0
}

fun main() {
    a := Lock{id: 1}
    b := a.clone()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:17: error: cannot copy Lock because Lock has a custom @drop (release) and must be released once. Move or borrow it with &amp;
        b := a.clone()
                    ^</pre></div>
</div></details>
<details><summary>@drop release requires one parameter, *Lock to modify and release or Lock to take ownership <span>— e152_drop_param.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Lock {
    id: int
}

@drop
fun release(l: &amp;Lock) {
}

fun main() {
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:5: error: @drop release requires one parameter, *Lock to modify and release or Lock to take ownership
    fun release(l: &amp;Lock) {
        ^</pre></div>
</div></details>
<details><summary>unused result of twice(...) (int). Use x := twice(...) or explicitly discard it with _ = twice(...) <span>— e153_result_dropped.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun twice(x: int) -&gt; int {
    return x * 2
}

fun main() {
    twice(3)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:10: error: unused result of twice(...) (int). Use x := twice(...) or explicitly discard it with _ = twice(...)
        twice(3)
             ^</pre></div>
</div></details>
<details><summary>'?.' expects T?, got Hero. Use h.name directly <span>— e154_opt_field_not_option.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Hero {
    name: string
}

fun main() {
    h := Hero{name: "Ian"}
    n := h?.name
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:13: error: '?.' expects T?, got Hero. Use h.name directly
        n := h?.name
                ^</pre></div>
</div></details>
<details><summary>{4} contains only a number. Use {{4}} for literal braces or a raw regex r"…" to preserve \d{4} <span>— e155_interp_number.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:regex"

fun main() {
    date := regex.compile("\\d{4}-\\d{2}")?
    _ = date
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:31: error: {4} contains only a number. Use {{4}} for literal braces or a raw regex r"…" to preserve \d{4}
        date := regex.compile("\\d{4}-\\d{2}")?
                                  ^
example.k:4:37: error: {2} contains only a number. Use {{2}} for literal braces or a raw regex r"…" to preserve \d{4}
        date := regex.compile("\\d{4}-\\d{2}")?
                                        ^
example.k:4:43: error: ? propagates a string error. The function must return T or string
        date := regex.compile("\\d{4}-\\d{2}")?
                                              ^</pre></div>
</div></details>
<details><summary>text is modified while l borrows it on every iteration (line 5). The data may move or be freed. Make the change after the loop or use l.clone() <span>— e156_iter_text_changed.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:strings"

fun main() {
    text := "a\nb".clone()
    for l in &amp;strings.each_line(&amp;text) {
        text.push(l)
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:9: error: text is modified while l borrows it on every iteration (line 5). The data may move or be freed. Make the change after the loop or use l.clone()
            text.push(l)
            ^
example.k:6:19: error: push modifies text while this argument borrows the same value via text. Pass a copy with .clone()
            text.push(l)
                      ^
example.k:6:9: error: text changes, but l (line 5) borrows it and is used again on line 6. Copy it with l := strings.each_line(&amp;text).clone() or finish using l first
            text.push(l)
            ^</pre></div>
</div></details>
<details><summary>first outlives the value text it borrows. Copy it with (strings.each_line(&amp;text, *it) or "").clone() <span>— e157_iter_outlives.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:strings"

fun main() {
    first: &amp;string = {}
    {
        text := "x\ny".clone()
        it: strings.Lines = {}
        first = strings.each_line(&amp;text, *it) or ""
    }
    _ = first.len
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:47: error: first outlives the value text it borrows. Copy it with (strings.each_line(&amp;text, *it) or "").clone()
            first = strings.each_line(&amp;text, *it) or ""
                                                  ^</pre></div>
</div></details>
<details><summary>total: T = Point, but Point has no field area or function area(x: Point). Required: [T: has area] <span>— e158_has_missing.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Point {
    x: int
}

fun total[T: has area](shapes: &amp;list[T]) -&gt; f64 {
    sum := 0.0
    for s in &amp;shapes {
        sum += area(s)
    }
    return sum
}

fun main() {
    ps: list[Point] = {{x: 1}}
    _ = total(ps)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:14: error: total: T = Point, but Point has no field area or function area(x: Point). Required: [T: has area]
        _ = total(ps)
                 ^</pre></div>
</div></details>
<details><summary>via changes the length of xs (grow (push), example.k:6), which is a borrowed slice. Pass the whole list or a copy made with .clone() <span>— e159_slice_resized.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun grow(xs: *list[int]) {
    xs.push(1)
}

fun via(xs: *list[int]) {
    grow(*xs)
}

fun main() {
    nums: list[int] = {9, 8, 7}
    via(*nums[1..])
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:11:14: error: via changes the length of xs (grow (push), example.k:6), which is a borrowed slice. Pass the whole list or a copy made with .clone()
        via(*nums[1..])
                 ^</pre></div>
</div></details>
<details><summary>cannot modify v: v is a read-only slice of a borrowed list <span>— e160_slice_view_var.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:sort"

fun main() {
    nums: list[int] = {3, 2, 1}
    v := &amp;nums[0..2]
    sort.asc(*v)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:15: error: cannot modify v: v is a read-only slice of a borrowed list
        sort.asc(*v)
                  ^
example.k:6:15: error: v is a read-only slice of a borrowed list. To modify a range, pass it directly to asc(&amp;xs[a..b])
        sort.asc(*v)
                  ^</pre></div>
</div></details>
<details><summary>Count is an iterator. Call it on each iteration with for x in c.next() <span>— e161_iter_no_call.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Count {
    at: int
}

fun next(c: *Count) -&gt; int? {
    if c.at &gt;= 3 {
        return none
    }
    c.at += 1
    return c.at
}

fun main() {
    c: Count = {}
    for x in &amp;c {
        _ = x
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:15: error: Count is an iterator. Call it on each iteration with for x in c.next()
        for x in &amp;c {
                  ^</pre></div>
</div></details>
<details><summary>text changes, but b (line 7) borrows it and is used again on line 9. Copy it with b := inner(&amp;text).clone() or finish using b first <span>— e163_view_result_changed.k</span></summary><div class="inner">
<p>A function returning a slice of an argument returns a borrow, as strings.trim does.</p>
<div class="code"><pre class="k">fun inner(s: &amp;string) -&gt; &amp;string {
    return s[1..s.len - 1]
}

fun main() {
    text := "[ёж]".clone()
    b := &amp;inner(&amp;text)
    text.push("!")
    _ = b.len
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:5: error: text changes, but b (line 7) borrows it and is used again on line 9. Copy it with b := inner(&amp;text).clone() or finish using b first
        text.push("!")
        ^</pre></div>
</div></details>
<details><summary>last outlives the value t it borrows. Copy it with t[0..4].clone() <span>— e164_view_var_outlives.k</span></summary><div class="inner">
<p>A borrowed variable makes no copy. If the owner would die first, use .clone().</p>
<div class="code"><pre class="k">fun main() {
    last: &amp;string = {}
    for i in 0..3 {
        t := "circle {i}".clone()
        last = t[0..4]
    }
    _ = last.len
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:17: error: last outlives the value t it borrows. Copy it with t[0..4].clone()
            last = t[0..4]
                    ^</pre></div>
</div></details>
<details><summary>-&gt; &amp;T describes a borrowed return value. A struct owns its fields. Store only the position (at: int) and pass the string separately: fun next(it: *Token, s: &amp;string) -&gt; string?, for x in next(*it, &amp;text) <span>— e167_no_view_attr.k</span></summary><div class="inner">
<p>@view was removed. Let the structure own the data and pass the string to an iterator that stores an index.</p>
<div class="code"><pre class="k">@view
struct Token {
    text: string
}

fun main() {
    t: Token = {}
    _ = t.text.len
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:2: error: -&gt; &amp;T describes a borrowed return value. A struct owns its fields. Store only the position (at: int) and pass the string separately: fun next(it: *Token, s: &amp;string) -&gt; string?, for x in next(*it, &amp;text)
    @view
     ^</pre></div>
</div></details>
<details><summary>expected an owned list[int], found a borrowed slice. Use name := &amp;... for reading or .clone() for a copy <span>— e168_view_field.k</span></summary><div class="inner">
<p>An owned field cannot hold a borrowed slice of another list.</p>
<div class="code"><pre class="k">struct Bad {
    part: list[int]
}

fun first(xs: &amp;list[int]) -&gt; &amp;list[int] {
    return xs[0..1]
}

fun main() {
    xs: list[int] = {1, 2}
    b := Bad{part: first(&amp;xs)}
    _ = b.part.len
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:11:25: error: expected an owned list[int], found a borrowed slice. Use name := &amp;... for reading or .clone() for a copy
        b := Bad{part: first(&amp;xs)}
                            ^</pre></div>
</div></details>
<details><summary>swap_parts: mutable slices xs[0..3] and xs[2..5] may overlap. Use disjoint bounds such as xs[0..2], xs[2..4] or a shared boundary xs[..i], xs[i..] <span>— e169_two_parts_overlap.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun swap_parts(a: *list[int], b: *list[int]) {
}

fun main() {
    xs: list[int] = {1, 2, 3, 4, 5, 6}
    swap_parts(*xs[0..3], *xs[2..5])
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:15: error: swap_parts: mutable slices xs[0..3] and xs[2..5] may overlap. Use disjoint bounds such as xs[0..2], xs[2..4] or a shared boundary xs[..i], xs[i..]
        swap_parts(*xs[0..3], *xs[2..5])
                  ^</pre></div>
</div></details>
<details><summary>nums changes, but m (line 7) borrows it and is used again on line 9. Copy it with m := middle(&amp;nums).clone() or finish using m first <span>— e172_view_list_result_changed.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun middle(xs: &amp;list[int]) -&gt; &amp;list[int] {
    return xs[1..xs.len - 1]
}

fun main() {
    nums: list[int] = {1, 2, 3, 4}
    m := &amp;middle(&amp;nums)
    nums.push(5)
    _ = m.len
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:5: error: nums changes, but m (line 7) borrows it and is used again on line 9. Copy it with m := middle(&amp;nums).clone() or finish using m first
        nums.push(5)
        ^</pre></div>
</div></details>
<details><summary>cannot use set[Format] because Format assigns explicit numbers. Sets use sequential bits. Use u32 with bit masks and &amp; or | <span>— e173_enum_values_set.k</span></summary><div class="inner">
<div class="code"><pre class="k">enum Format u32 {
    RGBA8 = 37
}

fun main() {
    s: set[Format] = {}
    x := Format(5)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:8: error: cannot use set[Format] because Format assigns explicit numbers. Sets use sequential bits. Use u32 with bit masks and &amp; or |
        s: set[Format] = {}
           ^
example.k:7:17: error: Format has no variant with numeric value 5
        x := Format(5)
                    ^</pre></div>
</div></details>
<details><summary>expected MeshId, found TexId <span>— e174_distinct_handles.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Mesh {
    n: int
}
struct Tex {
    w: int
}
distinct MeshId: handle[Mesh]
distinct TexId: handle[Tex]
distinct Color: vec4

fun draw(m: &amp;MeshId, t: &amp;TexId) {
}

fun main() {
    meshes: pool[Mesh] = {}
    texs: pool[Tex] = {}
    m := MeshId(meshes.add({n: 1}))
    t := TexId(texs.add({w: 1}))
    draw(t, m)
    c: Color = {1, 1, 1, 1}
    v: vec4 = c
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:19:10: error: expected MeshId, found TexId
        draw(t, m)
             ^
example.k:19:13: error: expected TexId, found MeshId
        draw(t, m)
                ^
example.k:21:15: error: expected vec4, found Color
        v: vec4 = c
                  ^</pre></div>
</div></details>
<details><summary>f16 is for storage only. Use h = f16(f32(h) + x) <span>— e175_f16_math.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    h := f16(1)
    h += f32(2)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:5: error: f16 is for storage only. Use h = f16(f32(h) + x)
        h += f32(2)
        ^</pre></div>
</div></details>
<details><summary>cur.s changes, but w (line 12) borrows it and is used again on line 14. Copy it with w := word(*cur).clone() or finish using w first <span>— e176_view_field_changed.k</span></summary><div class="inner">
<p>While a borrow of c.s is in use, c.s cannot change. A separate field such as c.at can.</p>
<div class="code"><pre class="k">struct Cursor {
    s: string
    at: int
}

fun word(c: *Cursor) -&gt; &amp;string {
    return c.s[0..1]
}

fun main() {
    cur := Cursor{s: "ab"}
    w := &amp;word(*cur)
    cur.s.push("!")
    _ = w.len
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:13:9: error: cur.s changes, but w (line 12) borrows it and is used again on line 14. Copy it with w := word(*cur).clone() or finish using w first
        cur.s.push("!")
            ^</pre></div>
</div></details>
<details><summary>expected i32, found int <span>— e176_widen_narrow.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: int = 5
    b: i32 = a
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:14: error: expected i32, found int
        b: i32 = a
                 ^</pre></div>
</div></details>
<details><summary>a changes, but b (line 4) borrows it and is used again on line 6. Copy it with b := a.clone() or finish using b first <span>— e177_view_var_changed.k</span></summary><div class="inner">
<p>b borrows a, so a cannot change until the last use of b.</p>
<div class="code"><pre class="k">fun main() {
    a: list[int] = {}
    a.push(1)
    b := &amp;a
    a.push(2)
    _ = b.len
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:5: error: a changes, but b (line 4) borrows it and is used again on line 6. Copy it with b := a.clone() or finish using b first
        a.push(2)
        ^</pre></div>
</div></details>
<details><summary>expected int, found u64 <span>— e177_widen_sign.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: u64 = 5
    b: int = a
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:14: error: expected int, found u64
        b: int = a
                 ^</pre></div>
</div></details>
<details><summary>expected f32, found f64 <span>— e178_widen_float.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: f64 = 5
    b: f32 = a
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:14: error: expected f32, found f64
        b: f32 = a
                 ^</pre></div>
</div></details>
<details><summary>for over m.get("a") would never finish because get returns the same value each time. Use if v := m.get("a") { ... } for one lookup <span>— e179_for_get.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[string, int] = {}
    m["a"] = 1
    for v in &amp;m.get("a") {
        _ = v
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:20: error: for over m.get("a") would never finish because get returns the same value each time. Use if v := m.get("a") { ... } for one lookup
        for v in &amp;m.get("a") {
                       ^</pre></div>
</div></details>
<details><summary>cannot modify v.values[...]: v is a loop item. Use for v in *... to modify it <span>— e179_large_readonly.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Big {
    values: int[5]
}

fun main() {
    xs: list[Big] = {}
    xs.push(Big{})
    for v in &amp;xs {
        v.values[0] = 1
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:17: error: cannot modify v.values[...]: v is a loop item. Use for v in *... to modify it
            v.values[0] = 1
                    ^</pre></div>
</div></details>
<details><summary>m is modified while xs borrows it (line 4). Inserting or removing elements could invalidate xs. Move the change after if <span>— e180_map_insert_borrow.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, list[int]] = {}
    m[1].push(1)
    if xs := &amp;m.get(1) {
        m[2].push(2)
        assert(xs.len == 1)
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:10: error: m is modified while xs borrows it (line 4). Inserting or removing elements could invalidate xs. Move the change after if
            m[2].push(2)
             ^</pre></div>
</div></details>
<details><summary>cannot modify xs during iteration over xs (line 8). Adding, removing or replacing elements can invalidate the current element. Apply changes after the loop <span>— e181_large_for_resize.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Big {
    values: int[5]
}

fun main() {
    xs: list[Big] = {}
    xs.push(Big{})
    for v in &amp;xs {
        xs.push(Big{})
        assert(v.values[0] == 0)
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:9: error: cannot modify xs during iteration over xs (line 8). Adding, removing or replacing elements can invalidate the current element. Apply changes after the loop
            xs.push(Big{})
            ^</pre></div>
</div></details>
<details><summary>e was already moved in spawn(...) on line 17, parameter e: Enemy. To keep using e, pass e.clone() <span>— e181_own_moved.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Enemy {
    name: string
    path: list[vec2]
}

struct World {
    enemies: list[Enemy]
}

fun spawn(w: *World, e: Enemy) {
    w.enemies.push(e)
}

fun main() {
    w: World = {}
    e := Enemy{name: "wolf"}
    spawn(*w, e)
    e.path.push({1, 1})
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:18:5: error: e was already moved in spawn(...) on line 17, parameter e: Enemy. To keep using e, pass e.clone()
        e.path.push({1, 1})
        ^</pre></div>
</div></details>
<details><summary>missing iterator state it for each_line. A for loop creates it automatically in for x in each_line(...). Here declare it: strings.Lines and pass it to each_line(..., &amp;it) <span>— e182_iter_outside_for.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:strings"

fun main() {
    text := "a\nb"
    l := strings.each_line(text)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:27: error: missing iterator state it for each_line. A for loop creates it automatically in for x in each_line(...). Here declare it: strings.Lines and pass it to each_line(..., &amp;it)
        l := strings.each_line(text)
                              ^</pre></div>
</div></details>
<details><summary>temp changes — relay(...) releases it with temp.reset(), but t (line 14) borrows it and is used again on line 21. Copy it with t := "one {one}".clone() or finish using t first <span>— e182_temp_callback.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:temp"
import "std:fmt"

fun invoke(f: fun()) {
    f()
}

fun relay(f: fun()) {
    invoke(f)
}

fun main() {
    one := 1
    t := &amp;"one {one}"
    f := fun() {
        temp.reset()
    }
    relay(f)
    two := 2
    u := &amp;"two {two}"
    fmt.println("{t} {u}")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:18:10: error: temp changes — relay(...) releases it with temp.reset(), but t (line 14) borrows it and is used again on line 21. Copy it with t := "one {one}".clone() or finish using t first
        relay(f)
             ^</pre></div>
</div></details>
<details><summary>x[a, b] supplies multiple type arguments, as in Pair[int, string]{...}. Use a single index for xs[i] <span>— e183_index_comma.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {1, 2}
    _ = xs[0, 1]
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:15: error: x[a, b] supplies multiple type arguments, as in Pair[int, string]{...}. Use a single index for xs[i]
        _ = xs[0, 1]
                  ^</pre></div>
</div></details>
<details><summary>temp changes — f(...) releases it with temp.reset(), but t (line 6) borrows it and is used again on line 13. Copy it with t := "one {one}".clone() or finish using t first <span>— e183_temp_value.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:temp"
import "std:fmt"

fun main() {
    one := 1
    t := &amp;"one {one}"
    f := fun() {
        temp.reset()
    }
    f()
    two := 2
    u := &amp;"two {two}"
    fmt.println("{t} {u}")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:10:6: error: temp changes — f(...) releases it with temp.reset(), but t (line 6) borrows it and is used again on line 13. Copy it with t := "one {one}".clone() or finish using t first
        f()
         ^</pre></div>
</div></details>
<details><summary>names changes, but t (line 15) borrows it and is used again on line 17. Copy it with t := names[0].clone() or finish using t first <span>— e184_global_effect.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

names: list[string] = {}

fun mutate() {
    names.clear()
}

fun indirect(f: fun()) {
    f()
}

fun main() {
    names.push("one")
    t := &amp;names[0]
    indirect(mutate)
    fmt.println(t)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:16:13: error: names changes, but t (line 15) borrows it and is used again on line 17. Copy it with t := names[0].clone() or finish using t first
        indirect(mutate)
                ^</pre></div>
</div></details>
<details><summary>temp changes — f(...) releases it with temp.reset(), but t (line 14) borrows it and is used again on line 17. Copy it with t := "one {one}".clone() or finish using t first <span>— e185_temp_returned.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:temp"
import "std:fmt"

type Reset fun()

fun make() -&gt; Reset {
    return fun() {
        temp.reset()
    }
}

fun main() {
    one := 1
    t := &amp;"one {one}"
    f := make()
    f()
    fmt.println(t)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:16:6: error: temp changes — f(...) releases it with temp.reset(), but t (line 14) borrows it and is used again on line 17. Copy it with t := "one {one}".clone() or finish using t first
        f()
         ^</pre></div>
</div></details>
<details><summary>temp changes — a.run(...) releases it with temp.reset(), but t (line 10) borrows it and is used again on line 15. Copy it with t := "one {one}".clone() or finish using t first <span>— e186_temp_field.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:temp"
import "std:fmt"

struct Action {
    run: fun()
}

fun main() {
    one := 1
    t := &amp;"one {one}"
    a := Action{run: fun() {
        temp.reset()
    }}
    a.run()
    fmt.println(t)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:14:10: error: temp changes — a.run(...) releases it with temp.reset(), but t (line 10) borrows it and is used again on line 15. Copy it with t := "one {one}".clone() or finish using t first
        a.run()
             ^</pre></div>
</div></details>
<details><summary>cannot modify names during iteration over names (line 9). Adding, removing or replacing elements can invalidate the current element. Apply changes after the loop <span>— e187_global_iteration.k</span></summary><div class="inner">
<div class="code"><pre class="k">names: list[string] = {}

fun mutate() {
    names.clear()
}

fun main() {
    names.push("one")
    for name in &amp;names {
        mutate()
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:10:15: error: cannot modify names during iteration over names (line 9). Adding, removing or replacing elements can invalidate the current element. Apply changes after the loop
            mutate()
                  ^</pre></div>
</div></details>
<details><summary>temp changes — reset_value(...) releases it with temp.reset(), but t (line 11) borrows it and is used again on line 13. Copy it with t := "one {one}".clone() or finish using t first <span>— e188_effect_after_widen.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:temp"
import "std:fmt"

fun reset_value() -&gt; i32 {
    temp.reset();
    return 0
}

fun main() {
    one := 1
    t := &amp;"one {one}"
    result := reset_value() + one
    fmt.println("{t} {result}")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:26: error: temp changes — reset_value(...) releases it with temp.reset(), but t (line 11) borrows it and is used again on line 13. Copy it with t := "one {one}".clone() or finish using t first
        result := reset_value() + one
                             ^</pre></div>
</div></details>
<details><summary>temp changes — a.run(...) releases it with temp.reset(), but t (line 10) borrows it and is used again on line 16. Copy it with t := "one {one}".clone() or finish using t first <span>— e189_callback_field_assign.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:temp"
import "std:fmt"

struct Action {
    run: fun()
}

fun main() {
    one := 1
    t := &amp;"one {one}"
    a := Action{run: fun() {}}
    a.run = fun() {
        temp.reset()
    }
    a.run()
    fmt.println(t)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:10: error: temp changes — a.run(...) releases it with temp.reset(), but t (line 10) borrows it and is used again on line 16. Copy it with t := "one {one}".clone() or finish using t first
        a.run()
             ^</pre></div>
</div></details>
<details><summary>temp changes — xs[...](...) releases it with temp.reset(), but t (line 10) borrows it and is used again on line 16. Copy it with t := "one {one}".clone() or finish using t first <span>— e190_callback_list_push.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:temp"
import "std:fmt"

struct Action {
    run: fun()
}

fun main() {
    one := 1
    t := &amp;"one {one}"
    xs: list[fun()] = {fun() {}}
    xs.push(fun() {
        temp.reset()
    })
    xs[1]()
    fmt.println(t)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:10: error: temp changes — xs[...](...) releases it with temp.reset(), but t (line 10) borrows it and is used again on line 16. Copy it with t := "one {one}".clone() or finish using t first
        xs[1]()
             ^</pre></div>
</div></details>
<details><summary>temp changes — a.run(...) releases it with temp.reset(), but t (line 16) borrows it and is used again on line 20. Copy it with t := "one {one}".clone() or finish using t first <span>— e191_callback_mut_parameter.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:temp"
import "std:fmt"

struct Action {
    run: fun()
}

fun replace(a: *Action) {
    a.run = fun() {
        temp.reset()
    }
}

fun main() {
    one := 1
    t := &amp;"one {one}"
    a := Action{run: fun() {}}
    replace(*a)
    a.run()
    fmt.println(t)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:19:10: error: temp changes — a.run(...) releases it with temp.reset(), but t (line 16) borrows it and is used again on line 20. Copy it with t := "one {one}".clone() or finish using t first
        a.run()
             ^</pre></div>
</div></details>
<details><summary>take(replacement) replaces the entire map. Use m.remove(k) to remove one key and return V? <span>— e192_map_take_key.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, int] = {}
    _ = m.take(1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:15: error: take(replacement) replaces the entire map. Use m.remove(k) to remove one key and return V?
        _ = m.take(1)
                  ^</pre></div>
</div></details>
<details><summary>take(replacement) replaces the entire pool. Use p.remove(h) to remove one element and return T? <span>— e193_pool_take_handle.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    p: pool[int] = {}
    h := p.add(1)
    _ = p.take(h)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:15: error: take(replacement) replaces the entire pool. Use p.remove(h) to remove one element and return T?
        _ = p.take(h)
                  ^</pre></div>
</div></details>
<details><summary>m changes, but view (line 4) borrows it and is used again on line 6. Copy it with view := m[1].clone() or finish using view first <span>— e194_map_remove_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, list[int]] = {}
    m[1].push(7)
    view := &amp;m[1]
    mine := m.remove(1)
    assert(view[0] == 7)
    _ = mine
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:13: error: m changes, but view (line 4) borrows it and is used again on line 6. Copy it with view := m[1].clone() or finish using view first
        mine := m.remove(1)
                ^</pre></div>
</div></details>
<details><summary>unused result of remove(...) (int). Use x := remove(...) or explicitly discard it with _ = remove(...) <span>— e195_remove_custom_result.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Thing {
    n: int
}

fun remove(t: *Thing) -&gt; int {
    return t.n
}

fun main() {
    t := Thing{n: 7}
    remove(*t)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:11:11: error: unused result of remove(...) (int). Use x := remove(...) or explicitly discard it with _ = remove(...)
        remove(*t)
              ^</pre></div>
</div></details>
<details><summary>expected bool, found bool? <span>— e196_remove_bool.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, bool] = {}
    m[1] = false
    removed: bool = m.remove(1)
    _ = removed
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:29: error: expected bool, found bool?
        removed: bool = m.remove(1)
                                ^</pre></div>
</div></details>
<details><summary>put -&gt; before the return type, as in fun name(...) -&gt; T <span>— e214_missing_arrow.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun value() int {
    return 1
}

fun main() {
    _ = value()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:13: error: put -&gt; before the return type, as in fun name(...) -&gt; T
    fun value() int {
                ^</pre></div>
</div></details>
<details><summary>a declaration starts with a keyword: fun value ... <span>— e215_old_declaration.k</span></summary><div class="inner">
<div class="code"><pre class="k">value fun() -&gt; int {
    return 1
}

fun main() {
    _ = value()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:1: error: a declaration starts with a keyword: fun value ...
    value fun() -&gt; int {
    ^</pre></div>
</div></details>
<details><summary>pub applies to package declarations and struct fields <span>— e216_pub_local.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun invalid(pub a, b: int) {}

fun main() {
    pub a, b: int = {}, {}
    pub c := 0
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:20: error: pub applies to package declarations and struct fields
    fun invalid(pub a, b: int) {}
                       ^
example.k:4:12: error: local declarations cannot be pub
        pub a, b: int = {}, {}
               ^
example.k:5:9: error: local declarations cannot be pub
        pub c := 0
            ^</pre></div>
</div></details>
<details><summary>m changes, but values (line 4) borrows it and is used again on line 6. Copy it with values := m[0].clone() or finish using values first <span>— e217_map_reserve_borrow.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, list[int]] = {}
    m[0].push(1)
    values := &amp;m[0]
    m.reserve(100)
    assert(values[0] == 1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:5: error: m changes, but values (line 4) borrows it and is used again on line 6. Copy it with values := m[0].clone() or finish using values first
        m.reserve(100)
        ^</pre></div>
</div></details>
<details><summary>frame changes, but title (line 4) borrows it and is used again on line 6. Copy it with title := "FPS: {fps}".clone() or finish using title first <span>— e249_arena_string_reset.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    frame: arena = {}
    fps := 120
    title: string in frame = "FPS: {fps}"
    frame.reset()
    assert(title.len &gt; 0)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:5: error: frame changes, but title (line 4) borrows it and is used again on line 6. Copy it with title := "FPS: {fps}".clone() or finish using title first
        frame.reset()
        ^</pre></div>
</div></details>
<details><summary>frame changes, but part (line 4) borrows it and is used again on line 6. Copy it with part := text[0..5].clone() or finish using part first <span>— e250_arena_string_slice_reset.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    frame: arena = {}
    text: string in frame = "hello world"
    part := &amp;text[0..5]
    frame.reset()
    assert(part == "hello")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:5: error: frame changes, but part (line 4) borrows it and is used again on line 6. Copy it with part := text[0..5].clone() or finish using part first
        frame.reset()
        ^</pre></div>
</div></details>
<details><summary>outside outlives the value frame it borrows. Copy it with text.clone() <span>— e251_arena_string_escape.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    outside: &amp;string = {}
    {
        frame: arena = {}
        text: string in frame = "local"
        outside = text
    }
    assert(outside == "local")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:19: error: outside outlives the value frame it borrows. Copy it with text.clone()
            outside = text
                      ^</pre></div>
</div></details>
<details><summary>arena methods: .reset(), .reserve(bytes), .used(), .reserved(), .peak(), .growths() <span>— e252_arena_free_removed.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    frame: arena = {}
    frame.free()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:15: error: arena methods: .reset(), .reserve(bytes), .used(), .reserved(), .peak(), .growths()
        frame.free()
                  ^</pre></div>
</div></details>
<details><summary>frame changes, but title (line 3) borrows it and is used again on line 6. Copy it with title := "local".clone() or finish using title first <span>— e254_arena_string_defer.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    frame: arena = {}
    title: string in frame = "local"
    defer assert(title.len == 5)
    frame.reset()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:5: error: frame changes, but title (line 3) borrows it and is used again on line 6. Copy it with title := "local".clone() or finish using title first
        frame.reset()
        ^</pre></div>
</div></details>
<details><summary>frame changes, but title (line 3) borrows it and is used again on line 7. Copy it with title := {}.clone() or finish using title first <span>— e255_arena_string_empty_reset.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    frame: arena = {}
    title: string in frame = {}
    n := 7
    title = "item {n}"
    frame.reset()
    assert(title.len &gt; 0)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:5: error: frame changes, but title (line 3) borrows it and is used again on line 7. Copy it with title := {}.clone() or finish using title first
        frame.reset()
        ^</pre></div>
</div></details>
<details><summary>g.items changes, but view (line 13) borrows it and is used again on line 16. Copy it with view := g.items[0..1].clone() or finish using view first <span>— e256_arena_reset_callback.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct State {
    mem: arena;
    items: list[int] in mem
}
g: State = {}

fun reset_global() {
    g.mem.reset()
}

fun main() {
    g.items.push(1)
    view := &amp;g.items[0..1]
    f := reset_global
    f()
    assert(view[0] == 1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:6: error: g.items changes, but view (line 13) borrows it and is used again on line 16. Copy it with view := g.items[0..1].clone() or finish using view first
        f()
         ^</pre></div>
</div></details>
<details><summary>frame changes, but text (line 8) borrows it and is used again on line 10. Copy it with text := make(*frame).clone() or finish using text first <span>— e257_arena_returned_view_reset.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun make(a: *arena) -&gt; &amp;string {
    text: string in a = "value"
    return text
}

fun main() {
    frame: arena = {}
    text := &amp;make(*frame)
    frame.reset()
    assert(text == "value")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:5: error: frame changes, but text (line 8) borrows it and is used again on line 10. Copy it with text := make(*frame).clone() or finish using text first
        frame.reset()
        ^</pre></div>
</div></details>
<details><summary>bad: arena g.mem is passed for allocation and modified through g.mem at the same time. Use one access path <span>— e258_arena_global_alias.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct State {
    mem: arena
}
g: State = {}

fun bad(memory: *arena) -&gt; &amp;string {
    text: string in memory = "before reset"
    g.mem.reset()
    return text
}

fun main() {
    text := &amp;bad(*g.mem)
    assert(text == "before reset")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:13:18: error: bad: arena g.mem is passed for allocation and modified through g.mem at the same time. Use one access path
        text := &amp;bad(*g.mem)
                     ^</pre></div>
</div></details>
<details><summary>bad: arena state.mem is passed for allocation and modified through state at the same time. Use one access path <span>— e259_arena_argument_alias.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct State {
    mem: arena
}

fun bad(memory: *arena, state: *State) {
    text: string in memory = "before reset"
    state.mem.reset()
    assert(text.len &gt; 0)
}

fun main() {
    state: State = {}
    bad(*state.mem, *state)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:13:9: error: bad: arena state.mem is passed for allocation and modified through state at the same time. Use one access path
        bad(*state.mem, *state)
            ^
example.k:13:9: error: bad: arena state.mem is passed for allocation and modified through state.mem at the same time. Use one access path
        bad(*state.mem, *state)
            ^</pre></div>
</div></details>
<details><summary>cannot modify frame across parallel iterations. Write only to xs[i] (loop variable i), the current x in for x in *xs, or a private reduction such as sum += <span>— e262_arena_parallel.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    frame: arena = {}
    parallel for i in 0..100 {
        title: string in frame = "{i}"
        assert(title.len &gt; 0)
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:9: error: cannot modify frame across parallel iterations. Write only to xs[i] (loop variable i), the current x in for x in *xs, or a private reduction such as sum +=
            title: string in frame = "{i}"
            ^</pre></div>
</div></details>
<details><summary>cannot modify frame across parallel iterations. Write only to xs[i] (loop variable i), the current x in for x in *xs, or a private reduction such as sum += <span>— e263_arena_parallel_call.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun fill(memory: *arena, n: int) {
    text: string in memory = "{n}"
    assert(text.len &gt; 0)
}

fun main() {
    frame: arena = {}
    parallel for i in 0..100 {
        fill(*frame, i)
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:15: error: cannot modify frame across parallel iterations. Write only to xs[i] (loop variable i), the current x in for x in *xs, or a private reduction such as sum +=
            fill(*frame, i)
                  ^</pre></div>
</div></details>
<details><summary>frame changes, but argument frame (line 8) borrows it and is used again on line 8. Copy it with argument frame := frame.clone() or finish using argument frame first <span>— e264_arena_initializer_move.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun consume(memory: arena) -&gt; string {
    memory.reset();
    return "gone"
}

fun main() {
    frame: arena = {}
    title: string in frame = "a long prefix which needs the arena builder before the call: {consume(frame)}"
    assert(title.len &gt; 0)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:101: error: frame changes, but argument frame (line 8) borrows it and is used again on line 8. Copy it with argument frame := frame.clone() or finish using argument frame first
        title: string in frame = "a long prefix which needs the arena builder before the call: {consume(frame)}"
                                                                                                        ^</pre></div>
</div></details>
<details><summary>p.memory changes, but view (line 8) borrows it and is used again on line 10. Copy it with view := p.title.clone() or finish using view first <span>— e265_arena_field_reset.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Labels {
    memory: arena;
    title: string in memory
}

fun main() {
    p: Labels = {title: "old"}
    view := &amp;p.title
    p.memory.reset()
    assert(view == "old")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:7: error: p.memory changes, but view (line 8) borrows it and is used again on line 10. Copy it with view := p.title.clone() or finish using view first
        p.memory.reset()
          ^</pre></div>
</div></details>
<details><summary>this string belongs to an arena. Modify it through its struct to preserve the binding. Pass *p <span>— e267_arena_field_ref.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Labels {
    memory: arena;
    title: string in memory
}

fun change(text: *string) {
    text = "changed"
}

fun main() {
    p: Labels = {};
    change(*p.title)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:15: error: this string belongs to an arena. Modify it through its struct to preserve the binding. Pass *p
        change(*p.title)
                  ^</pre></div>
</div></details>
<details><summary>saved outlives the value p.memory it borrows. Copy it with p.title.clone() <span>— e268_arena_field_escape.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Labels {
    memory: arena;
    title: string in memory
}

fun main() {
    saved: &amp;string = {}
    {
        p: Labels = {title: "old"};
        saved = p.title
    }
    assert(saved == "old")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:10:19: error: saved outlives the value p.memory it borrows. Copy it with p.title.clone()
            saved = p.title
                      ^</pre></div>
</div></details>
<details><summary>p.title changes, but saved (line 12) borrows it and is used again on line 14. Copy it with saved := caption(&amp;p).clone() or finish using saved first <span>— e269_arena_field_returned_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Labels {
    memory: arena;
    title: string in memory
}

fun caption(p: &amp;Labels) -&gt; &amp;string {
    return p.title
}

fun main() {
    p: Labels = {title: "old"}
    saved := &amp;caption(&amp;p)
    p.memory.reset()
    assert(saved == "old")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:13:19: error: p.title changes, but saved (line 12) borrows it and is used again on line 14. Copy it with saved := caption(&amp;p).clone() or finish using saved first
        p.memory.reset()
                      ^</pre></div>
</div></details>
<details><summary>labels.memory changes, but argument labels (line 14) borrows it and is used again on line 14. Copy it with argument labels := labels.clone() or finish using argument labels first <span>— e270_arena_field_initializer_callback.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Labels {
    memory: arena;
    title: string in memory
}
labels: Labels = {}

fun clear() -&gt; int {
    labels.memory.reset();
    return 1
}

fun main() {
    reset := clear
    labels.title = "long prefix which uses the arena builder before calling reset: {reset()}"
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:14:90: error: labels.memory changes, but argument labels (line 14) borrows it and is used again on line 14. Copy it with argument labels := labels.clone() or finish using argument labels first
        labels.title = "long prefix which uses the arena builder before calling reset: {reset()}"
                                                                                             ^
example.k:14:90: error: labels.title changes, but argument labels (line 14) borrows it and is used again on line 14. Copy it with argument labels := labels.clone() or finish using argument labels first
        labels.title = "long prefix which uses the arena builder before calling reset: {reset()}"
                                                                                             ^</pre></div>
</div></details>
<details><summary>p changes, but saved (line 10) borrows it and is used again on line 12. Copy it with saved := p.title.clone() or finish using saved first <span>— e271_arena_field_move.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Labels {
    memory: arena;
    title: string in memory
}

fun consume(p: Labels) {}

fun main() {
    p: Labels = {title: "old"}
    saved := &amp;p.title
    consume(p)
    assert(saved == "old")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:11:13: error: p changes, but saved (line 10) borrows it and is used again on line 12. Copy it with saved := p.title.clone() or finish using saved first
        consume(p)
                ^</pre></div>
</div></details>
<details><summary>declare arena memory before title so it outlives its contents <span>— e272_arena_field_order.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Labels {
    title: string in memory;
    memory: arena
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:22: error: declare arena memory before title so it outlives its contents
        title: string in memory;
                         ^</pre></div>
</div></details>
<details><summary>cannot modify labels.title across parallel iterations. Write only to xs[i] (loop variable i), the current x in for x in *xs, or a private reduction such as sum += <span>— e273_arena_field_parallel.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Labels {
    memory: arena;
    title: string in memory
}

fun main() {
    labels: Labels = {}
    parallel for i in 0..10 {
        labels.title = "{i}"
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:29: error: cannot modify labels.title across parallel iterations. Write only to xs[i] (loop variable i), the current x in for x in *xs, or a private reduction such as sum +=
            labels.title = "{i}"
                                ^</pre></div>
</div></details>
<details><summary>cannot modify memory across parallel iterations. Write only to xs[i] (loop variable i), the current x in for x in *xs, or a private reduction such as sum += <span>— e274_arena_reserve_parallel.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    memory: arena = {}
    parallel for i in 0..10 {
        memory.reserve(1024)
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:23: error: cannot modify memory across parallel iterations. Write only to xs[i] (loop variable i), the current x in for x in *xs, or a private reduction such as sum +=
            memory.reserve(1024)
                          ^</pre></div>
</div></details>
<details><summary>frame changes, but text (line 16) borrows it and is used again on line 18. Copy it with text := twice(*frame).clone() or finish using text first <span>— e275_arena_forwarded_return_reset.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun label(memory: *arena) -&gt; &amp;string {
    text: string in memory = "value"
    return text
}

fun forward(memory: *arena) -&gt; &amp;string {
    return label(*memory)
}

fun twice(memory: *arena) -&gt; &amp;string {
    return forward(*memory)
}

fun main() {
    frame: arena = {}
    text := &amp;twice(*frame)
    frame.reset()
    assert(text == "value")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:17:5: error: frame changes, but text (line 16) borrows it and is used again on line 18. Copy it with text := twice(*frame).clone() or finish using text first
        frame.reset()
        ^</pre></div>
</div></details>
<details><summary>text changes, but borrowed (line 5) borrows it and is used again on line 7. Copy it with borrowed := string(text).clone() or finish using borrowed first <span>— e277_string_clear_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    text: string = "first"
    borrowed := &amp;string(text)
    text.clear()
    fmt.println(borrowed)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:5: error: text changes, but borrowed (line 5) borrows it and is used again on line 7. Copy it with borrowed := string(text).clone() or finish using borrowed first
        text.clear()
        ^</pre></div>
</div></details>
<details><summary>text changes, but borrowed (line 5) borrows it and is used again on line 7. Copy it with borrowed := string(text).clone() or finish using borrowed first <span>— e278_string_reserve_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    text: string = "first"
    borrowed := &amp;string(text)
    text.reserve(1000)
    fmt.println(borrowed)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:5: error: text changes, but borrowed (line 5) borrows it and is used again on line 7. Copy it with borrowed := string(text).clone() or finish using borrowed first
        text.reserve(1000)
        ^</pre></div>
</div></details>
<details><summary>cannot call .clear on a read-only string (&amp;string or s[a..b]). Make an owned copy or accept a *string parameter <span>— e279_string_clear_readonly.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun modify(text: &amp;string) {
    text.clear()
}

fun main() {
    modify("read only")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:10: error: cannot call .clear on a read-only string (&amp;string or s[a..b]). Make an owned copy or accept a *string parameter
        text.clear()
             ^</pre></div>
</div></details>
<details><summary>cannot call .clear on a read-only string (&amp;string or s[a..b]). Make an owned copy or accept a *string parameter <span>— e280_string_clear_arena.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    memory: arena = {}
    text: string in memory = "read only"
    text.clear()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:10: error: cannot call .clear on a read-only string (&amp;string or s[a..b]). Make an owned copy or accept a *string parameter
        text.clear()
             ^</pre></div>
</div></details>
<details><summary>json.Raw requires import "std:json" <span>— e342_json_raw_import.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    value: json.Raw = {};
    _ = value
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:12: error: json.Raw requires import "std:json"
        value: json.Raw = {};
               ^</pre></div>
</div></details>
<details><summary>json.Raw takes no type arguments <span>— e343_json_raw_params.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:json"

fun main() {
    value: json.Raw[int] = {};
    _ = value
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:12: error: json.Raw takes no type arguments
        value: json.Raw[int] = {};
               ^</pre></div>
</div></details>
<details><summary>a was already moved in b (line 3). To keep using a, b := a.clone() <span>— e350_fixed_container_move.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: list[int] = {1}
    b := a
    assert(b.len == 1)
    assert(a.len == 1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:12: error: a was already moved in b (line 3). To keep using a, b := a.clone()
        assert(a.len == 1)
               ^</pre></div>
</div></details>
<details><summary>a changes, but b (line 3) borrows it and is used again on line 5. Copy it with b := a.clone() or finish using b first <span>— e351_explicit_view_changed.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := "Ada".clone()
    b := &amp;a
    a.clear()
    assert(b == "Ada")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:5: error: a changes, but b (line 3) borrows it and is used again on line 5. Copy it with b := a.clone() or finish using b first
        a.clear()
        ^</pre></div>
</div></details>
<details><summary>a borrowed result may refer only to borrowed parameters or static data: a copy (.clone()) <span>— e352_invalid_view_result.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun make() -&gt; &amp;string {
    return "fresh".clone()
}

fun main() {
    _ = make()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:5: error: a borrowed result may refer only to borrowed parameters or static data: a copy (.clone())
    fun make() -&gt; &amp;string {
        ^
example.k:2:25: error: cannot return a borrow of a value released here. Return an owned string
        return "fresh".clone()
                            ^</pre></div>
</div></details>
<details><summary>a was already moved in b (line 9). To keep using a, b := a.clone() <span>— e353_drop_still_moves.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct File {
    fd: int
}

@drop fun close(f: *File) {}

fun main() {
    a := File{fd: 7}
    b := a
    assert(b.fd == 7 &amp;&amp; a.fd == 7)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:10:25: error: a was already moved in b (line 9). To keep using a, b := a.clone()
        assert(b.fd == 7 &amp;&amp; a.fd == 7)
                            ^</pre></div>
</div></details>
<details><summary>use part := &amp;source or part: &amp;T for read access <span>— e354_bad_view.k</span></summary><div class="inner">
<p>Malformed contextual view declarations must report errors, never dereference the null statement returned by parser recovery.</p>
<div class="code"><pre class="k">fun main() {
    a := "Ada".clone()
    view int list, := a
    assert(b == a)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:5: error: use part := &amp;source or part: &amp;T for read access
        view int list, := a
        ^
example.k:3:10: error: put the name before the type, as in list: int
        view int list, := a
             ^
example.k:3:5: error: a borrow binds one name to one value, as in part := &amp;source
        view int list, := a
        ^</pre></div>
</div></details>
<details><summary>a borrowed result may refer only to borrowed parameters or static data: a new string <span>— e355_view_local_escape.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun invalid() -&gt; &amp;string {
    source := "Ada".clone()
    part: &amp;string = &amp;source
    return part
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:5: error: a borrowed result may refer only to borrowed parameters or static data: a new string
    fun invalid() -&gt; &amp;string {
        ^
example.k:4:12: error: invalid would return a string borrowing source (a local variable), which is released on return. Return an owned string
        return part
               ^</pre></div>
</div></details>
<details><summary>rows changes, but name (line 7) borrows it and is used again on line 9. Copy it with name := rows[0].name.clone() or finish using name first <span>— e356_indexed_string_loan.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Row {
    name: string
}

fun main() {
    rows: list[Row] = {{name: "wire"}}
    name := rows[0].name
    rows.clear()
    assert(name == "wire")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:5: error: rows changes, but name (line 7) borrows it and is used again on line 9. Copy it with name := rows[0].name.clone() or finish using name first
        rows.clear()
        ^</pre></div>
</div></details>
<details><summary>clean would borrow a value released at the end of this statement. Copy it with strings.trim(strings.replace(" a;b ", ";", ",")).clone() <span>— e357_explicit_temporary_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:strings"

fun main() {
    clean := &amp;strings.trim(strings.replace(" a;b ", ";", ","))
    assert(clean == "a,b")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:27: error: clean would borrow a value released at the end of this statement. Copy it with strings.trim(strings.replace(" a;b ", ";", ",")).clone()
        clean := &amp;strings.trim(strings.replace(" a;b ", ";", ","))
                              ^</pre></div>
</div></details>
<details><summary>value was already moved in choose(...) on line 12, parameter value: Owner. To keep using value, pass value.clone() <span>— e358_choice_effect_order.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Owner {
    label: string
    scale: f32
}

fun choose(value: Owner) -&gt; bool {
    return value.label.len &gt; 0
}

fun main() {
    value := Owner{label: "owned", scale: 2}
    x := (choose(value) ? 148 : 100) * value.scale
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:40: error: value was already moved in choose(...) on line 12, parameter value: Owner. To keep using value, pass value.clone()
        x := (choose(value) ? 148 : 100) * value.scale
                                           ^</pre></div>
</div></details>
<details><summary>types differ: int and f32. Convert explicitly with int(x), f32(x), etc. <span>— e359_choice_typed_integers.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    left, right := 148, 100
    scale: f32 = 2
    cond := true
    x := (cond ? left : right) * scale
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:32: error: types differ: int and f32. Convert explicitly with int(x), f32(x), etc.
        x := (cond ? left : right) * scale
                                   ^</pre></div>
</div></details>
<details><summary>append a byte with text.push(u8(value)). Strings have no push_byte <span>— e360_string_byte_hint.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    text: string = {}
    text.push_byte(65)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:10: error: append a byte with text.push(u8(value)). Strings have no push_byte
        text.push_byte(65)
             ^</pre></div>
</div></details>
<details><summary>package private_zero/library not found. Expected a directory or a .k file at ./private_zero/library <span>— e361_private_named_literal.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "private_zero/library"

fun main() {
    _ = library.Hidden{text: "forbidden"}
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:1: error: package private_zero/library not found. Expected a directory or a .k file at ./private_zero/library
    import "private_zero/library"
    ^</pre></div>
</div></details>
<details><summary>package private_zero/library not found. Expected a directory or a .k file at ./private_zero/library <span>— e362_private_positional_literal.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "private_zero/library"

fun main() {
    _ = library.Hidden{"forbidden", 1}
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:1: error: package private_zero/library not found. Expected a directory or a .k file at ./private_zero/library
    import "private_zero/library"
    ^</pre></div>
</div></details>
<details><summary>package private_zero/library not found. Expected a directory or a .k file at ./private_zero/library <span>— e363_private_field_access.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "private_zero/library"

fun main() {
    value := library.Hidden{};
    _ = value.text
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:1: error: package private_zero/library not found. Expected a directory or a .k file at ./private_zero/library
    import "private_zero/library"
    ^</pre></div>
</div></details>
<details><summary>3 names on the left but one value of type int, int on the right <span>— e364_result_case_arity.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun pair() -&gt; (int, int) or string {
    return ok {1, 2}
}

fun main() {
    switch result_value in pair() {
    case ok:
        a, b, c := result_value;
    case fail:
        message := result_value;
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:9: error: 3 names on the left but one value of type int, int on the right
            a, b, c := result_value;
            ^</pre></div>
</div></details>
<details><summary>source changes, but text (line 9) borrows it and is used again on line 11. Copy it with text := result_value.clone() or finish using text first <span>— e365_result_case_view_loan.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun views(text: &amp;string) -&gt; (&amp;string, int) or string {
    return ok {text, 3}
}

fun main() {
    source: string = "kept"
    switch result_value in views(&amp;source) {
    case ok:
        text, number := result_value;
        source.clear();
        assert(text.len == number)
    case fail:
        message := result_value;
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:10:9: error: source changes, but text (line 9) borrows it and is used again on line 11. Copy it with text := result_value.clone() or finish using text first
            source.clear();
            ^</pre></div>
</div></details>
<details><summary>none is a keyword. Choose another name <span>— e366_keyword_none.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    none: bool[17]
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:5: error: none is a keyword. Choose another name
        none: bool[17]
        ^</pre></div>
</div></details>
<details><summary>return is a keyword. Choose another name <span>— e367_keyword_parameter.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun f(return: int) {}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:7: error: return is a keyword. Choose another name
    fun f(return: int) {}
          ^</pre></div>
</div></details>
<details><summary>if is a keyword. Choose another name <span>— e368_keyword_field.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Value {
    if: int
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:5: error: if is a keyword. Choose another name
        if: int
        ^</pre></div>
</div></details>
<details><summary>switch is a keyword. Choose another name <span>— e369_keyword_declaration.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun switch () {}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:5: error: switch is a keyword. Choose another name
    fun switch () {}
        ^</pre></div>
</div></details>
<details><summary>values changes, but ref (line 3) borrows it and is used again on line 5. Copy it with ref: int = ... or finish using ref first <span>— e370_local_ref_reallocation.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    values: list[int] = {1}
    ref := *values[0]
    values.clear()
    assert(ref == 1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:5: error: values changes, but ref (line 3) borrows it and is used again on line 5. Copy it with ref: int = ... or finish using ref first
        values.clear()
        ^</pre></div>
</div></details>
<details><summary>values changes, but ref (line 3) borrows it and is used again on line 5. Copy it with ref: int = ... or finish using ref first <span>— e371_local_ref_write_lifetime.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    values: list[int] = {1}
    ref := *values[0]
    values.clear()
    ref = 2
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:5: error: values changes, but ref (line 3) borrows it and is used again on line 5. Copy it with ref: int = ... or finish using ref first
        values.clear()
        ^</pre></div>
</div></details>
<details><summary>values[...] changes, but first (line 3) borrows it and is used again on line 6. Copy it with first: int = ... or finish using first first <span>— e372_local_ref_overlap.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    values: list[int] = {1}
    first := *values[0]
    second := *values[0]
    second = 3
    assert(first == 3)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:22: error: values[...] changes, but first (line 3) borrows it and is used again on line 6. Copy it with first: int = ... or finish using first first
        second := *values[0]
                         ^
example.k:5:15: error: values[...] changes, but first (line 3) borrows it and is used again on line 6. Copy it with first: int = ... or finish using first first
        second = 3
                  ^</pre></div>
</div></details>
<details><summary>cannot modify values[...]: values is a read-only parameter. Use values: *list[int] to allow changes <span>— e373_local_ref_readonly.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun read(values: &amp;list[int]) {
    ref := *values[0];
    ref = 2
}

fun main() {
    values: list[int] = {1};
    read(&amp;values)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:19: error: cannot modify values[...]: values is a read-only parameter. Use values: *list[int] to allow changes
        ref := *values[0];
                      ^</pre></div>
</div></details>
<details><summary>resize changes the length of values (push, example.k:3), which is a borrowed slice. Pass the whole list or a copy made with .clone() <span>— e374_local_ref_resize_effect.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun resize(values: *list[int]) {
    ref := *values;
    ref.push(2)
}

fun main() {
    values: list[int] = {1};
    resize(*values[..])
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:19: error: resize changes the length of values (push, example.k:3), which is a borrowed slice. Pass the whole list or a copy made with .clone()
        resize(*values[..])
                      ^</pre></div>
</div></details>
<details><summary>values changes, but ref (line 5) borrows it and is used again on line 7. Copy it with ref: int = ... or finish using ref first <span>— e375_local_ref_arena_reset.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    memory: arena
    values: list[int] in memory
    values.push(1)
    ref := *values[0]
    memory.reset()
    assert(ref == 1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:17: error: values changes, but ref (line 5) borrows it and is used again on line 7. Copy it with ref: int = ... or finish using ref first
        memory.reset()
                    ^</pre></div>
</div></details>
<details><summary>a borrowed result may refer only to borrowed parameters or static data: a new list <span>— e376_local_ref_escape.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun dangling() -&gt; &amp;int {
    values: list[int] = {1}
    ref := *values[0]
    return ref
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:5: error: a borrowed result may refer only to borrowed parameters or static data: a new list
    fun dangling() -&gt; &amp;int {
        ^
example.k:4:12: error: dangling would return a string borrowing values[...] (a local variable), which is released on return. Return an owned string
        return ref
               ^</pre></div>
</div></details>
<details><summary>value changes, but name (line 4) borrows it and is used again on line 6. Copy it with name := ref.clone() or finish using name first <span>— e377_local_ref_read_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    value: string = "owned"
    ref := *value
    name := &amp;ref
    ref.clear()
    assert(name.len == 5)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:5: error: value changes, but name (line 4) borrows it and is used again on line 6. Copy it with name := ref.clone() or finish using name first
        ref.clear()
        ^</pre></div>
</div></details>
<details><summary>read modifies dir while this argument borrows the same value via dir. Pass a copy with .clone() <span>— e378_view_literal_alias.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Config {
    dir: string
}

fun read(config: &amp;Config, changed: *string) {
    changed.clear();
    assert(config.dir.len &gt; 0)
}

fun main() {
    dir: string = "dir";
    read({dir: dir}, *dir)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:10: error: read modifies dir while this argument borrows the same value via dir. Pass a copy with .clone()
        read({dir: dir}, *dir)
             ^</pre></div>
</div></details>
<details><summary>dir changes, but argument {dir: dir} (line 16) borrows it and is used again on line 16. Copy it with argument {dir: dir} := {dir: dir}.clone() or finish using argument {dir: dir} first <span>— e379_view_literal_later_effect.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Config {
    dir: string
}

fun clear(value: *string) -&gt; int {
    value.clear();
    return 0
}

fun read(config: &amp;Config, ignored: int) {
    assert(config.dir.len &gt; 0)
}

fun main() {
    dir: string = "dir";
    read({dir: dir}, clear(*dir))
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:16:27: error: dir changes, but argument {dir: dir} (line 16) borrows it and is used again on line 16. Copy it with argument {dir: dir} := {dir: dir}.clone() or finish using argument {dir: dir} first
        read({dir: dir}, clear(*dir))
                              ^</pre></div>
</div></details>
<details><summary>package view_literal/core not found. Expected a directory or a .k file at ./view_literal/core <span>— e380_view_literal_result_loan.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "view_literal/core"

fun main() {
    dir: string = "dir"
    part := core.directory({dir: dir})
    dir.clear()
    assert(part.len == 3)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:1: error: package view_literal/core not found. Expected a directory or a .k file at ./view_literal/core
    import "view_literal/core"
    ^</pre></div>
</div></details>
<details><summary>borrow returns a borrow of config. Pass an existing aligned value instead of a temporary <span>— e381_view_literal_address_escape.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Config {
    count: int
}

fun borrow(config: &amp;Config) -&gt; &amp;Config {
    return config
}

fun main() {
    result := &amp;borrow({count: 1});
    _ = result.count
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:10:23: error: borrow returns a borrow of config. Pass an existing aligned value instead of a temporary
        result := &amp;borrow({count: 1});
                          ^
example.k:10:22: error: result would borrow a value released at the end of this statement. Keep an owned copy with result: &amp;Config = ...
        result := &amp;borrow({count: 1});
                         ^</pre></div>
</div></details>
<details><summary>expected &amp;list[string], found list[string] <span>— e382_view_literal_array_escape.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Config {
    names: list[string]
}

fun names(config: &amp;Config) -&gt; &amp;list[string] {
    return config.names
}

fun main() {
    dir: string = "dir";
    result := &amp;names({names: {dir}});
    _ = result.len
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:19: error: expected &amp;list[string], found list[string]
        return config.names
                      ^
example.k:11:21: error: result would borrow a value released at the end of this statement. Keep an owned copy with result := xs[a..b].clone()
        result := &amp;names({names: {dir}});
                        ^</pre></div>
</div></details>
<details><summary>asm: 'error' is missing from the operand list <span>— e384_asm_operands.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: u64
    unsafe {
        asm(a) {
            "nop # Example\t{error}"
        }
        asm(a, out a) {
            "nop # {a}"
        }
        asm(out a) {
            "nop"
        }
        asm(a) {
            "nop # {a + 1}"
        }
        asm() {
            "nop # }"
        }
        asm() {
            "nop\0"
        }
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:30: error: asm: 'error' is missing from the operand list
                "nop # Example\t{error}"
                                 ^
example.k:7:20: error: asm: duplicate operand 'a'
            asm(a, out a) {
                       ^
example.k:10:17: error: asm: output 'a' is missing from the instructions
            asm(out a) {
                    ^
example.k:14:21: error: asm: expected a listed operand name inside {…}
                "nop # {a + 1}"
                        ^
example.k:17:20: error: asm: unexpected '}'. Escape a literal brace with '}}'
                "nop # }"
                       ^
example.k:20:17: error: asm: null byte in instruction
                "nop\0"
                    ^</pre></div>
</div></details>
<details><summary>asm requires unsafe { ... } because the compiler cannot verify memory safety here <span>— e384_asm_types.k</span></summary><div class="inner">
<div class="box note"><div class="h">Native environment</div><pre>Requires native execution. The test excludes web targets.</pre></div>
<div class="code"><pre class="k">const fixed: u64 = 7

fun sample(text: &amp;string) {
    asm() {
        "nop"
    }
    unsafe {
        asm(out fixed) {
            "nop # {fixed}"
        }
        asm(text) {
            "nop # {text}"
        }
    }
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:5: error: asm requires unsafe { ... } because the compiler cannot verify memory safety here
        asm() {
        ^
example.k:8:17: error: expected a variable, field or element, found a temporary value
            asm(out fixed) {
                    ^
example.k:11:13: error: asm: 'text' has type &amp;string. Expected an integer, pointer, f32 or f64
            asm(text) {
                ^</pre></div>
</div></details>
<details><summary>channels require owned values: map[int, ptr[int]] cannot be transferred between threads (map[int, ptr[int]] (value) → raw pointer ptr[int]) <span>— e387_chan_nested_pointer.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    queue := chan[map[int, ptr[int]]](1)
    _ = queue
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:14: error: channels require owned values: map[int, ptr[int]] cannot be transferred between threads (map[int, ptr[int]] (value) → raw pointer ptr[int])
        queue := chan[map[int, ptr[int]]](1)
                 ^</pre></div>
</div></details>
<details><summary>mutex requires owned values: box[Record] cannot be transferred between threads (box[Record] → Record.address → raw pointer ptr[int]) <span>— e387_mutex_nested_pointer.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Record {
    address: ptr[int]
}

fun main() {
    record: box[Record]
    protected := mutex[box[Record]](record)
    _ = protected
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:18: error: mutex requires owned values: box[Record] cannot be transferred between threads (box[Record] → Record.address → raw pointer ptr[int])
        protected := mutex[box[Record]](record)
                     ^</pre></div>
</div></details>
<details><summary>shared requires owned values: Snapshot cannot be transferred between threads (Snapshot.address → raw pointer ptr[int]) <span>— e387_shared_forward_payload.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Registry {
    snapshot: shared[Snapshot]
}

struct Snapshot {
    address: ptr[int]
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:15: error: shared requires owned values: Snapshot cannot be transferred between threads (Snapshot.address → raw pointer ptr[int])
        snapshot: shared[Snapshot]
                  ^</pre></div>
</div></details>
<details><summary>task requires owned values: Address[int] cannot be transferred between threads (Address[int].pointer → raw pointer ptr[int]) <span>— e387_task_handle_nested_pointer.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Address[T] {
    pointer: ptr[T]
}

fun main() {
    job: task[Address[int]]
    _ = job
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:10: error: task requires owned values: Address[int] cannot be transferred between threads (Address[int].pointer → raw pointer ptr[int])
        job: task[Address[int]]
             ^</pre></div>
</div></details>
<details><summary>passing consume to a task: Envelope cannot be transferred between threads (Envelope.records → list[Record?] → Record? → Record.address → raw pointer ptr[int]) <span>— e387_task_nested_pointer_argument.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Envelope {
    children: list[Envelope]
    records: list[Record?]
}

struct Record {
    address: ptr[int]
}

fun consume(value: Envelope) {
    _ = value
}

fun main() {
    envelope: Envelope
    task consume(envelope)
    queue := chan[list[Envelope]](1)
    queue.close()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:16:5: error: passing consume to a task: Envelope cannot be transferred between threads (Envelope.records → list[Record?] → Record? → Record.address → raw pointer ptr[int])
        task consume(envelope)
        ^
example.k:17:14: error: channels require owned values: list[Envelope] cannot be transferred between threads (list[Envelope] → Envelope.records → list[Record?] → Record? → Record.address → raw pointer ptr[int])
        queue := chan[list[Envelope]](1)
                 ^</pre></div>
</div></details>
<details><summary>passing result to a task: result int or Address cannot be transferred between threads (int or Address (fail) → Address.pointer → raw pointer ptr[int]) <span>— e387_task_nested_pointer_result.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Address {
    pointer: ptr[int]
}

fun result() -&gt; int or Address {
    return ok 0
}

fun main() {
    job := task result()
    _ = job
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:10:12: error: passing result to a task: result int or Address cannot be transferred between threads (int or Address (fail) → Address.pointer → raw pointer ptr[int])
        job := task result()
               ^</pre></div>
</div></details>
<details><summary>passing consume to a thread: Value cannot be transferred between threads (Value (Address) → Address.pointer → raw pointer ptr[int]) <span>— e387_thread_nested_pointer_argument.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:thread"

struct Address {
    pointer: ptr[int]
}

union Value {
    int
    Address
}

fun consume(value: Value) {
    _ = value
}

fun main() {
    value: Value = 0
    worker := thread consume(value)
    _ = worker
    future: thread[Value]
    _ = future
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:18:15: error: passing consume to a thread: Value cannot be transferred between threads (Value (Address) → Address.pointer → raw pointer ptr[int])
        worker := thread consume(value)
                  ^
example.k:20:13: error: threads require owned values: Value cannot be transferred between threads (Value (Address) → Address.pointer → raw pointer ptr[int])
        future: thread[Value]
                ^</pre></div>
</div></details>
<details><summary>passing result to a thread: result ptr[int][2] cannot be transferred between threads (ptr[int][2] → raw pointer ptr[int]) <span>— e387_thread_nested_pointer_result.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:thread"

fun result() -&gt; (ptr[int])[2] {
    addresses: (ptr[int])[2]
    return addresses
}

fun main() {
    worker := thread result()
    _ = worker
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:15: error: passing result to a thread: result ptr[int][2] cannot be transferred between threads (ptr[int][2] → raw pointer ptr[int])
        worker := thread result()
                  ^</pre></div>
</div></details>
<details><summary>passing consume to a task accesses (via notify) global variable last_number (line 9). To avoid a data race, pass the value as an argument and return the result <span>— e387_worker_destructor_global.k</span></summary><div class="inner">
<div class="code"><pre class="k">last_number: int

struct Receipt {
    number: int
}

@drop
fun notify(receipt: *Receipt) {
    assert(receipt.number == last_number)
}

struct Envelope {
    receipts: list[Receipt]
}

fun consume(envelope: Envelope) {
    _ = envelope
}

fun transfer(envelope: Envelope) {
    task consume(envelope)
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:21:5: error: passing consume to a task accesses (via notify) global variable last_number (line 9). To avoid a data race, pass the value as an argument and return the result
        task consume(envelope)
        ^
example.k:21:5: error: passing consume to a task: Envelope cannot be transferred between threads (Envelope.receipts → list[Receipt] → destructor notify accesses mutable global last_number)
        task consume(envelope)
        ^</pre></div>
</div></details>
<details><summary>selected in parallel for accesses (via read_counter) mutable global counter (line 4). Pass the value as an argument to avoid sharing it across workers <span>— e388_parallel_callback_global.k</span></summary><div class="inner">
<div class="code"><pre class="k">counter: int = 3

fun read_counter(n: int) -&gt; int {
    return n + counter
}

fun selected(n: int) -&gt; int {
    return read_counter(n)
}

fun main() {
    callback := selected
    sum := 0
    parallel for i in 0..5 {
        if i &gt;= 0 {
            sum += callback(i)
        }
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:16:28: error: selected in parallel for accesses (via read_counter) mutable global counter (line 4). Pass the value as an argument to avoid sharing it across workers
                sum += callback(i)
                               ^</pre></div>
</div></details>
<details><summary>read_counter in parallel for accesses mutable global counter (line 4). Pass the value as an argument to avoid sharing it across workers <span>— e388_parallel_callback_unknown.k</span></summary><div class="inner">
<div class="code"><pre class="k">counter: int = 3

fun read_counter(n: int) -&gt; int {
    return n + counter
}

fun run_parallel(callback: fun(int) -&gt; int) -&gt; int {
    sum := 0
    parallel for i in 0..5 {
        sum += callback(i)
    }
    return sum
}

fun main() {
    selected := read_counter
    assert(selected(2) == 5)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:10:24: error: read_counter in parallel for accesses mutable global counter (line 4). Pass the value as an argument to avoid sharing it across workers
            sum += callback(i)
                           ^</pre></div>
</div></details>
<details><summary>clear_list in parallel for accesses (via verify_receipt) mutable global expected (line 9). Pass the value as an argument to avoid sharing it across workers <span>— e389_parallel_collection_cleanup.k</span></summary><div class="inner">
<div class="code"><pre class="k">expected: int = 7

struct Receipt {
    number: int
}

@drop
fun verify_receipt(receipt: *Receipt) {
    assert(receipt.number == expected)
}

struct Batch {
    memory: arena
    stored: list[Receipt] in memory
    listed: list[Receipt]
    mapped: map[int, Receipt]
    pooled: pool[Receipt]
}

fun clear_list(batch: *Batch) {
    batch.listed.clear()
}

fun clear_map(batch: *Batch) {
    batch.mapped.clear()
}

fun clear_pool(batch: *Batch) {
    batch.pooled.clear()
}

fun reset_arena(batch: *Batch) {
    batch.memory.reset()
}

fun main() {
    batches: Batch[2]
    for batch in *batches {
        batch.stored.push(Receipt{number: 7})
        batch.listed.push(Receipt{number: 7})
        batch.mapped[1] = Receipt{number: 7}
        _ = batch.pooled.add(Receipt{number: 7})
    }
    parallel for batch in *batches {
        clear_list(*batch)
        clear_map(*batch)
        clear_pool(*batch)
        reset_arena(*batch)
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:45:19: error: clear_list in parallel for accesses (via verify_receipt) mutable global expected (line 9). Pass the value as an argument to avoid sharing it across workers
            clear_list(*batch)
                      ^
example.k:46:18: error: clear_map in parallel for accesses (via verify_receipt) mutable global expected (line 9). Pass the value as an argument to avoid sharing it across workers
            clear_map(*batch)
                     ^
example.k:47:19: error: clear_pool in parallel for accesses (via verify_receipt) mutable global expected (line 9). Pass the value as an argument to avoid sharing it across workers
            clear_pool(*batch)
                      ^
example.k:48:20: error: reset_arena in parallel for accesses (via verify_receipt) mutable global expected (line 9). Pass the value as an argument to avoid sharing it across workers
            reset_arena(*batch)
                       ^</pre></div>
</div></details>
<details><summary>replace in parallel for accesses (via verify_receipt) mutable global expected (line 9). Pass the value as an argument to avoid sharing it across workers <span>— e389_parallel_replacement_cleanup.k</span></summary><div class="inner">
<div class="code"><pre class="k">expected: int = 7

struct Receipt {
    number: int
}

@drop
fun verify_receipt(receipt: *Receipt) {
    assert(receipt.number == expected)
}

fun replace(receipt: *Receipt) {
    receipt = Receipt{number: 7}
}

fun main() {
    receipts: Receipt[2] = {Receipt{number: 7}, Receipt{number: 7}}
    parallel for receipt in *receipts {
        replace(*receipt)
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:19:16: error: replace in parallel for accesses (via verify_receipt) mutable global expected (line 9). Pass the value as an argument to avoid sharing it across workers
            replace(*receipt)
                   ^</pre></div>
</div></details>
<details><summary>verify_receipt in parallel for accesses mutable global expected (line 9). Pass the value as an argument to avoid sharing it across workers <span>— e389_parallel_temporary_cleanup.k</span></summary><div class="inner">
<div class="code"><pre class="k">expected: int = 7

struct Receipt {
    number: int
}

@drop
fun verify_receipt(receipt: *Receipt) {
    assert(receipt.number == expected)
}

fun make_receipt(number: int) -&gt; Receipt {
    return Receipt{number: number}
}

fun main() {
    parallel for i in 0..3 {
        _ = make_receipt(i + 7)
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:18:25: error: verify_receipt in parallel for accesses mutable global expected (line 9). Pass the value as an argument to avoid sharing it across workers
            _ = make_receipt(i + 7)
                            ^</pre></div>
</div></details>
<details><summary>passing worker to a thread accesses (via prepare → verify_receipt) global variable expected (line 9). To avoid a data race, pass the value as an argument and return the result <span>— e389_worker_local_cleanup.k</span></summary><div class="inner">
<div class="code"><pre class="k">expected: int = 7

struct Receipt {
    number: int
}

@drop
fun verify_receipt(receipt: *Receipt) {
    assert(receipt.number == expected)
}

struct Report {
    receipts: list[Receipt]
}

fun prepare() {
    report := Report{receipts: {Receipt{number: 7}}}
    assert(report.receipts.len == 1)
}

fun worker() {
    prepare()
}

fun main() {
    job := thread worker()
    job.wait()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:26:12: error: passing worker to a thread accesses (via prepare → verify_receipt) global variable expected (line 9). To avoid a data race, pass the value as an argument and return the result
        job := thread worker()
               ^</pre></div>
</div></details>
<details><summary>write: mutable slices rows[0][..i] and rows[index(*i)][i..] may overlap. Use disjoint bounds such as xs[0..2], xs[2..4] or a shared boundary xs[..i], xs[i..] <span>— e400_slice_bound_alias.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:strings"

fun index(i: *int) -&gt; int {
    i = 0
    return 0
}

fun write(a: *list[string], b: *list[string]) {
    old := &amp;a[0]
    b[0] = strings.repeat("x", 1000)
    assert(old[0] == 'a')
}

fun main() {
    rows: list[list[string]] = {{strings.repeat("a", 1000), "second"}}
    i := 1
    write(*rows[0][..i], *rows[index(*i)][i..])
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:17:10: error: write: mutable slices rows[0][..i] and rows[index(*i)][i..] may overlap. Use disjoint bounds such as xs[0..2], xs[2..4] or a shared boundary xs[..i], xs[i..]
        write(*rows[0][..i], *rows[index(*i)][i..])
             ^</pre></div>
</div></details>
<details><summary>write: mutable slices xs[..cut] and xs[cut..] may overlap. Use disjoint bounds such as xs[0..2], xs[2..4] or a shared boundary xs[..i], xs[i..] <span>— e401_slice_bound_intermediate.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun change(cut: *int) -&gt; int {
    cut = 0
    return 7
}

fun write(a: *list[int], value: int, b: *list[int]) {
    a[0] = value
    b[0] = value
}

fun main() {
    xs: list[int] = {1, 2}
    cut := 1
    write(*xs[..cut], change(*cut), *xs[cut..])
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:14:10: error: write: mutable slices xs[..cut] and xs[cut..] may overlap. Use disjoint bounds such as xs[0..2], xs[2..4] or a shared boundary xs[..i], xs[i..]
        write(*xs[..cut], change(*cut), *xs[cut..])
             ^</pre></div>
</div></details>
<details><summary>group may wait inside lock. Release the lock before waiting <span>— e404_group_wait_in_lock.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun finish() {}

fun start_and_join() {
    group {
        task finish()
    }
}

fun main() {
    state := mutex[int](0)
    lock *state {
        group {
            task finish()
        }
        start_and_join()
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:9: error: group may wait inside lock. Release the lock before waiting
            group {
            ^
example.k:15:23: error: start_and_join may wait inside lock (operation group in start_and_join). Release the lock before calling it
            start_and_join()
                          ^</pre></div>
</div></details>
<details><summary>add modifies vals[...] while this argument borrows the same value via vals. Pass a copy with .clone() <span>— e410_overlap_read.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun add(dst: *list[int], src: &amp;list[int]) {
    dst[0] += src[0]
}

fun main() {
    vals: list[int] = {1, 2, 3}
    add(*vals[0..2], vals[1..3])
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:26: error: add modifies vals[...] while this argument borrows the same value via vals. Pass a copy with .clone()
        add(*vals[0..2], vals[1..3])
                             ^
example.k:7:26: error: add modifies vals[...][...] while this argument borrows the same value via vals. Pass a copy with .clone()
        add(*vals[0..2], vals[1..3])
                             ^</pre></div>
</div></details>
<details><summary>xs changes, but argument xs (line 12) borrows it and is used again on line 12. Copy it with argument xs := xs.clone() or finish using argument xs first <span>— e411_map_callback_factory.k</span></summary><div class="inner">
<div class="code"><pre class="k">xs: list[int]

fun pos(n: int) -&gt; bool = n &gt; 0

fun reset() -&gt; fun(&amp;int) -&gt; bool {
    xs.clear()
    return pos
}

fun main() {
    xs.push(1)
    values := xs.map(reset())
    assert(values.len == 1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:27: error: xs changes, but argument xs (line 12) borrows it and is used again on line 12. Copy it with argument xs := xs.clone() or finish using argument xs first
        values := xs.map(reset())
                              ^</pre></div>
</div></details>
<details><summary>values.map modifies values while this argument borrows the same value via values. Pass a copy with .clone() <span>— e412_map_source_mutation.k</span></summary><div class="inner">
<div class="code"><pre class="k">values: list[int]

fun edit(value: int) -&gt; bool {
    values.clear()
    return value &gt; 0
}

fun main() {
    values.push(1)
    mapped := values.map(edit)
    assert(mapped.len == 1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:10:15: error: values.map modifies values while this argument borrows the same value via values. Pass a copy with .clone()
        mapped := values.map(edit)
                  ^
example.k:10:25: error: values changes, but argument values (line 10) borrows it and is used again on line 10. Copy it with argument values := values.clone() or finish using argument values first
        mapped := values.map(edit)
                            ^</pre></div>
</div></details>
<details><summary>expected an expression after '?' in condition ? a : b. To propagate an error or none, use f()? without a space <span>— e414_suffix_space.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun value() -&gt; int or string = ok 5

fun forward() -&gt; int or string {
    n := value() ?
    return ok n
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:18: error: expected an expression after '?' in condition ? a : b. To propagate an error or none, use f()? without a space
        n := value() ?
                     ^</pre></div>
</div></details>
<details><summary>branches return different types: int? and &amp;string <span>— e415_optional_branches.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun invalid(flag: bool) -&gt; int? = flag ? none : "wrong"

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:40: error: branches return different types: int? and &amp;string
    fun invalid(flag: bool) -&gt; int? = flag ? none : "wrong"
                                           ^</pre></div>
</div></details>
<details><summary>expected a quoted path in import (...), such as "std:fmt" or name "package" <span>— e416_import_group_path.k</span></summary><div class="inner">
<div class="code"><pre class="k">import (
    "std:fmt"
    math
)

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:5: error: expected a quoted path in import (...), such as "std:fmt" or name "package"
        math
        ^</pre></div>
</div></details>
<details><summary>separate packages in import (...) with a newline or a comma <span>— e417_import_group_separator.k</span></summary><div class="inner">
<div class="code"><pre class="k">import ("std:fmt" "std:math")

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:19: error: separate packages in import (...) with a newline or a comma
    import ("std:fmt" "std:math")
                      ^</pre></div>
</div></details>
<details><summary>expected ')' after grouped imports <span>— e418_import_group_unclosed.k</span></summary><div class="inner">
<div class="code"><pre class="k">import (
    "std:fmt"

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:5: error: expected ')' after grouped imports
    fun main() {}
        ^</pre></div>
</div></details>
<details><summary>add a space before the ternary '?', as in condition ? (a) : b <span>— e419_parenthesized_ternary.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun choose(flag: bool) -&gt; int or string {
    return flag?(ok (3 + 7)) : (fail "missing")
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:16: error: add a space before the ternary '?', as in condition ? (a) : b
        return flag?(ok (3 + 7)) : (fail "missing")
                   ^</pre></div>
</div></details>
<details><summary>expected int or string, found int. Use '= ok value' for success <span>— e420_untagged_expression.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun bad() -&gt; int or string = 7

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:30: error: expected int or string, found int. Use '= ok value' for success
    fun bad() -&gt; int or string = 7
                                 ^</pre></div>
</div></details>
<details><summary>expected int or string, found string. Use 'return fail error' for failure <span>— e421_untagged_failure.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun bad(message: string) -&gt; int or string {
    return message
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:12: error: expected int or string, found string. Use 'return fail error' for failure
        return message
               ^</pre></div>
</div></details>
<details><summary>'?.' expects T?, got Cell or string. Use (read(...)?).count to propagate the error <span>— e422_result_optional_field.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Cell {
    count: int
}

fun read() -&gt; Cell or string = ok Cell{count: 1}

fun count() -&gt; int or string {
    return ok read()?.count
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:23: error: '?.' expects T?, got Cell or string. Use (read(...)?).count to propagate the error
        return ok read()?.count
                          ^</pre></div>
</div></details>
<details><summary>std:db: Player requires a primary key id: int <span>— e423_db_bad_id.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:db"

struct Player {
    id: string
}

struct Game {
    players: db.Table[Player]
}

fun main() -&gt; void or string {
    game: Game = db.open("test.db")?
    game.close()?
    return ok
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:21: error: std:db: Player requires a primary key id: int
        game: Game = db.open("test.db")?
                        ^
example.k:13:15: error: std:db: Player requires a primary key id: int
        game.close()?
                  ^
example.k:13:15: error: close[S = Game]: std:db: Player requires a primary key id: int
        game.close()?
                  ^
  see: std:db.k:359:13
        link := source(game)?
                ^
std:db.k:307:12: error: open[S = Game]: std:db: Player requires a primary key id: int
        return open(Config{path: path.clone(), cache_mb: cache_mb, durable: durable, create: create})
               ^
  see: std:db.k:338:5
        attach(*game, &amp;link, true)?
        ^</pre></div>
</div></details>
<details><summary>expected db.Column[Player, string], found db.Column[Player, int] <span>— e424_db_bad_column.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:db"

struct Player {
    id: int
    name: string
    coins: int
}

struct Game {
    players: db.Table[Player]
}

fun main() -&gt; void or string {
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    _ = game.players.where(p -&gt; p.coins == "5").count()?
    return ok
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:35: error: expected db.Column[Player, string], found db.Column[Player, int]
        _ = game.players.where(p -&gt; p.coins == "5").count()?
                                      ^</pre></div>
</div></details>
<details><summary>std:db: Player has no column missing <span>— e425_db_unknown_column.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:db"

struct Player {
    id: int
    name: string
    coins: int
}

struct Game {
    players: db.Table[Player]
}

fun main() -&gt; void or string {
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    _ = game.players.select(p -&gt; p.missing).all()?
    return ok
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:36: error: std:db: Player has no column missing
        _ = game.players.select(p -&gt; p.missing).all()?
                                       ^
example.k:15:45: error: int has no .all() operation. Define a function all with a compatible first parameter
        _ = game.players.select(p -&gt; p.missing).all()?
                                                ^
example.k:15:50: error: or break, or continue and or return require an optional or a result, got int
        _ = game.players.select(p -&gt; p.missing).all()?
                                                     ^</pre></div>
</div></details>
<details><summary>std:db: the right side of a comparison must be independent of the row <span>— e426_db_bad_predicate.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:db"

struct Player {
    id: int
    name: string
    coins: int
}

struct Game {
    players: db.Table[Player]
}

fun main() -&gt; void or string {
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    _ = game.players.where(p -&gt; p.coins == p.id).count()?
    return ok
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:46: error: std:db: the right side of a comparison must be independent of the row
        _ = game.players.where(p -&gt; p.coins == p.id).count()?
                                                 ^
example.k:15:50: error: int has no .count() operation. Define a function count with a compatible first parameter
        _ = game.players.where(p -&gt; p.coins == p.id).count()?
                                                     ^
example.k:15:57: error: or break, or continue and or return require an optional or a result, got int
        _ = game.players.where(p -&gt; p.coins == p.id).count()?
                                                            ^</pre></div>
</div></details>
<details><summary>std:db: .sum requires a numeric column <span>— e427_db_bad_score.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:db"

struct Player {
    id: int
    name: string
    coins: int
}

struct Game {
    players: db.Table[Player]
}

fun main() -&gt; void or string {
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    _ = game.players.sum(p -&gt; p.name)?
    return ok
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:33: error: std:db: .sum requires a numeric column
        _ = game.players.sum(p -&gt; p.name)?
                                    ^
example.k:15:38: error: or break, or continue and or return require an optional or a result, got int
        _ = game.players.sum(p -&gt; p.name)?
                                         ^</pre></div>
</div></details>
<details><summary>a lambda capturing amount is only valid as a direct function argument <span>— e428_arrow_capture_outlives.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    amount := 5
    bonus: fun(int) -&gt; int = n -&gt; n + amount
    _ = bonus(10)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:30: error: a lambda capturing amount is only valid as a direct function argument
        bonus: fun(int) -&gt; int = n -&gt; n + amount
                                 ^</pre></div>
</div></details>
<details><summary>call this capturing lambda directly without storing it or passing it on <span>— e429_arrow_capture_escape.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun store(f: fun(int) -&gt; int) -&gt; fun(int) -&gt; int {
    return f
}

fun main() {
    amount := 5
    _ = store(n -&gt; n + amount)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:12: error: call this capturing lambda directly without storing it or passing it on
        return f
               ^
example.k:2:12: error: expected fun(int) -&gt; int, found fun(int, &amp;int) -&gt; int
        return f
               ^</pre></div>
</div></details>
<details><summary>lambda expects 1 parameters, got 2 <span>— e430_arrow_arity.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    f: fun(int) -&gt; int = (a, b) -&gt; a + b
    _ = f(1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:26: error: lambda expects 1 parameters, got 2
        f: fun(int) -&gt; int = (a, b) -&gt; a + b
                             ^</pre></div>
</div></details>
<details><summary>cannot modify p: p is a read-only parameter. Use p: *Player to allow changes <span>— e431_ufcs_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Player {
    score: int
}

fun play(p: *Player) {
    p.score += 1
}

fun change(p: &amp;Player) {
    p.play()
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:10:5: error: cannot modify p: p is a read-only parameter. Use p: *Player to allow changes
        p.play()
        ^</pre></div>
</div></details>
<details><summary>add modifies player while this argument borrows the same value via player. Pass a copy with .clone() <span>— e432_ufcs_alias.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Player {
    score: int
    name: string
}

fun add(p: *Player, other: &amp;Player) {
    p.score += other.score
}

fun main() {
    player: Player
    player.add(&amp;player)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:17: error: add modifies player while this argument borrows the same value via player. Pass a copy with .clone()
        player.add(&amp;player)
                    ^
example.k:12:17: error: player.add modifies player.score while this argument borrows the same value via player. Pass a copy with .clone()
        player.add(&amp;player)
                    ^</pre></div>
</div></details>
<details><summary>cannot modify total: total is a read-only parameter. Use total: *int to allow changes <span>— e433_arrow_mut_capture.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    items: list[int] = {1, 2}
    total := 0
    items.each(x -&gt; total += x)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:21: error: cannot modify total: total is a read-only parameter. Use total: *int to allow changes
        items.each(x -&gt; total += x)
                        ^</pre></div>
</div></details>
<details><summary>a lambda needs a return value to infer its result type <span>— e434_arrow_infer_no_return.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    items: list[int] = {1, 2}
    _ = items.map(x -&gt; {})
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:19: error: a lambda needs a return value to infer its result type
        _ = items.map(x -&gt; {})
                      ^</pre></div>
</div></details>
<details><summary>read may wait inside lock (operation .recv() in receive). Release the lock before calling it <span>— e435_callback_lock_wait.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun receive(ch: chan[int]) -&gt; int? = ch.recv()

fun call_with_lock(read: fun(chan[int]) -&gt; int?, ch: chan[int]) {
    m := mutex[int](0)
    lock *m {
        m += read(ch) or 0
    }
}

fun main() {
    call_with_lock(receive, chan[int](1))
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:18: error: read may wait inside lock (operation .recv() in receive). Release the lock before calling it
            m += read(ch) or 0
                     ^</pre></div>
</div></details>
<details><summary>edit may wait inside lock (operation .recv() in -&gt;). Release the lock before calling it <span>— e436_db_wait.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:db"

struct Player {
    id: int
    score: int
}

struct Game {
    players: db.Table[Player]
}

fun main() -&gt; void or string {
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    scores := chan[int](1)
    game.players.update(1, p -&gt; {
        p.score = scores.recv() or 0
    })?
    return ok
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>std:db.k:654:13: error: edit may wait inside lock (operation .recv() in -&gt;). Release the lock before calling it
            edit(*row)
                ^</pre></div>
</div></details>
<details><summary>body may wait inside lock (operation time.sleep in sleep). Release the lock before calling it <span>— e437_db_sleep.k</span></summary><div class="inner">
<div class="code"><pre class="k">import (
    "std:db"
    "std:time"
)

struct Player {
    id: int
}

struct Game {
    players: db.Table[Player]
}

fun main() -&gt; void or string {
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    game.transaction(tx -&gt; {
        time.sleep(0.05)
    })?
    return ok
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>std:db.k:746:23: error: body may wait inside lock (operation time.sleep in sleep). Release the lock before calling it
            result := body(&amp;tx)
                          ^</pre></div>
</div></details>
<details><summary>'*' passes write access to a * parameter only, as in f(*x) <span>— e438_generic_view_amp.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Player {
    name: string
}

fun inspect[T](row: &amp;T) {}

fun main() {
    p := Player{name: "Kate"}
    inspect(*p)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:13: error: '*' passes write access to a * parameter only, as in f(*x)
        inspect(*p)
                ^</pre></div>
</div></details>
<details><summary>'*' passes write access to a * parameter only, as in f(*x) <span>— e439_overload_own_amp.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun score(n: int) -&gt; int = n

fun score(name: string) -&gt; int = name.len

fun main() {
    points := 7
    _ = score(*points)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:7:15: error: '*' passes write access to a * parameter only, as in f(*x)
        _ = score(*points)
                  ^</pre></div>
</div></details>
<details><summary>cannot modify p: p is borrowed with &amp; and can only be read. Use .clone() for a copy <span>— e440_lock_view_mutate.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Player {
    coins: int
}

fun spend(p: *Player) {
    p.coins -= 1
}

fun main() {
    player := mutex[Player]({})
    lock p := &amp;player {
        p.spend()
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:12:9: error: cannot modify p: p is borrowed with &amp; and can only be read. Use .clone() for a copy
            p.spend()
            ^</pre></div>
</div></details>
<details><summary>cannot modify player.names: player is borrowed with &amp; and can only be read. Use .clone() for a copy <span>— e441_lock_view_take.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Player {
    names: list[string]
}

fun main() {
    player := mutex[Player]({})
    lock &amp;player {
        _ = player.names.take()
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:20: error: cannot modify player.names: player is borrowed with &amp; and can only be read. Use .clone() for a copy
            _ = player.names.take()
                       ^</pre></div>
</div></details>
<details><summary>cannot modify n: n is borrowed with &amp; and can only be read. Use .clone() for a copy <span>— e442_lock_view_alias.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun set(x: *int) {
    x = 1
}

fun main() {
    m := mutex[int](0)
    lock n := &amp;m {
        set(*n)
    }
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:14: error: cannot modify n: n is borrowed with &amp; and can only be read. Use .clone() for a copy
            set(*n)
                 ^</pre></div>
</div></details>
<details><summary>pair: got chan[bool], expected chan[T] for parameter right <span>— e443_channel_generic_mismatch.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun pair[T](left: &amp;chan[T], right: &amp;chan[T]) {}

fun main() {
    a := chan[int](1)
    b := chan[bool](1)
    pair(a, b)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:6:13: error: pair: got chan[bool], expected chan[T] for parameter right
        pair(a, b)
                ^</pre></div>
</div></details>
<details><summary>cyclic type alias First <span>— e446_alias_cycle.k</span></summary><div class="inner">
<div class="code"><pre class="k">type First = Second
type Second = First

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:6: error: cyclic type alias First
    type First = Second
         ^</pre></div>
</div></details>
<details><summary>std:db: the right side of a comparison must be independent of the row <span>— e447_db_row_dependency.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:db"

struct Player {
    id: int
    score: int
}

struct Game {
    players: db.Table[Player]
}

fun main() -&gt; void or string {
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    _ = game.players
        .where(p -&gt; p.id == 1 || p.score &gt; p.id)
    return ok
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:46: error: std:db: the right side of a comparison must be independent of the row
            .where(p -&gt; p.id == 1 || p.score &gt; p.id)
                                                 ^</pre></div>
</div></details>
<details><summary>condition: got &amp;string, expected V for parameter value <span>— e448_db_predicate_type.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:db"

struct Player {
    id: int
    score: int
}

struct Game {
    players: db.Table[Player]
}

fun main() -&gt; void or string {
    game: Game = db.open(db.Config{storage: db.Storage.Memory})?
    _ = game.players
        .where(p -&gt; p.id == 1 || p.score == "unsafe")
    return ok
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:45: error: condition: got &amp;string, expected V for parameter value
            .where(p -&gt; p.id == 1 || p.score == "unsafe")
                                                ^
example.k:15:42: error: expected db.Condition, found int
            .where(p -&gt; p.id == 1 || p.score == "unsafe")
                                             ^</pre></div>
</div></details>
<details><summary>no standard package sqlite. Available packages: fmt, temp, thread, task, build, json, embed, runtime_task, args, binary, cbor, compute, crypto, csv, datetime, db, dbadmin, glob, heap, http, iter, jsonstream, markdown, math, net, os, process, rand, reflect, regex, rpc, sort, strings, tar, time, serverops, appclient, url, ws, xml, xz, zip <span>— e449_removed_sql.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:sqlite"
import "std:pg"

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:1:1: error: no standard package sqlite. Available packages: fmt, temp, thread, task, build, json, embed, runtime_task, args, binary, cbor, compute, crypto, csv, datetime, db, dbadmin, glob, heap, http, iter, jsonstream, markdown, math, net, os, process, rand, reflect, regex, rpc, sort, strings, tar, time, serverops, appclient, url, ws, xml, xz, zip
    import "std:sqlite"
    ^
example.k:2:1: error: no standard package pg. Available packages: fmt, temp, thread, task, build, json, embed, runtime_task, args, binary, cbor, compute, crypto, csv, datetime, db, dbadmin, glob, heap, http, iter, jsonstream, markdown, math, net, os, process, rand, reflect, regex, rpc, sort, strings, tar, time, serverops, appclient, url, ws, xml, xz, zip
    import "std:pg"
    ^</pre></div>
</div></details>
<details><summary>{x:.2} specifies decimal places for a float, got list[int] <span>— e450_print_spec.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    items: list[int] = {1, 2, 3}
    fmt.println("{items:.2} {items:x}")
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:19: error: {x:.2} specifies decimal places for a float, got list[int]
        fmt.println("{items:.2} {items:x}")
                      ^
example.k:5:30: error: {x:x} requires an integer, got list[int]
        fmt.println("{items:.2} {items:x}")
                                 ^</pre></div>
</div></details>
<details><summary>retain(...).each modifies xp while this argument borrows the same value via xp. Pass a copy with .clone() <span>— e451_retain_alias.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xp: list[int] = {5, 10, 20}
    xp
        .retain(p -&gt; p &gt;= xp[0])
        .each(p -&gt; p *= 2)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:17: error: retain(...).each modifies xp while this argument borrows the same value via xp. Pass a copy with .clone()
            .retain(p -&gt; p &gt;= xp[0])
                    ^
example.k:4:17: error: xp.each modifies xp while this argument borrows the same value via xp. Pass a copy with .clone()
            .retain(p -&gt; p &gt;= xp[0])
                    ^</pre></div>
</div></details>
<details><summary>via changes the length of xs (cut (retain), example.k:8), which is a borrowed slice. Pass the whole list or a copy made with .clone() <span>— e452_retain_slice.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun cut(xs: *list[int], minimum: int) {
    xs
        .retain(p -&gt; p &gt;= minimum)
        .each(p -&gt; p *= 2)
}

fun via(xs: *list[int]) {
    cut(*xs, 10)
}

fun main() {
    xs: list[int] = {1, 2, 3}
    via(*xs[1..])
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:13:12: error: via changes the length of xs (cut (retain), example.k:8), which is a borrowed slice. Pass the whole list or a copy made with .clone()
        via(*xs[1..])
               ^</pre></div>
</div></details>
<details><summary>cannot modify xs: xs is a read-only parameter. Use xs: *list[int] to allow changes <span>— e453_retain_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun cut(xs: &amp;list[int]) {
    xs
        .retain(p -&gt; p &gt; 0)
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:2:5: error: cannot modify xs: xs is a read-only parameter. Use xs: *list[int] to allow changes
        xs
        ^</pre></div>
</div></details>
<details><summary>expected bool, found int <span>— e454_retain_test.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {1, 2, 3}
    xs
        .retain(p -&gt; p + 1)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:4:24: error: expected bool, found int
            .retain(p -&gt; p + 1)
                           ^</pre></div>
</div></details>
<details><summary>teams changes, but argument teams[...].scores (line 17) borrows it and is used again on line 19. Copy it with argument teams[...].scores := teams[...].scores.clone() or finish using argument teams[...].scores first <span>— e455_retain_factory.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Team {
    scores: list[int]
}

teams: list[Team] = {{scores: {1, 2, 3}}}

fun double(p: *int) {
    p *= 2
}

fun action() -&gt; fun(*int) {
    teams.clear()
    return double
}

fun main() {
    teams[0].scores
        .retain(p -&gt; p &gt; 0)
        .each(action())
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:19:21: error: teams changes, but argument teams[...].scores (line 17) borrows it and is used again on line 19. Copy it with argument teams[...].scores := teams[...].scores.clone() or finish using argument teams[...].scores first
            .each(action())
                        ^</pre></div>
</div></details>
<details><summary>xp changes, but original (line 3) borrows it and is used again on line 6. Copy it with original := xp.clone() or finish using original first <span>— e456_retain_live_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xp: list[int] = {5, 10, 20}
    original := &amp;xp
    xp
        .retain(p -&gt; p &gt;= 10)
    assert(original.len &gt; 0)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:16: error: xp changes, but original (line 3) borrows it and is used again on line 6. Copy it with original := xp.clone() or finish using original first
            .retain(p -&gt; p &gt;= 10)
                   ^</pre></div>
</div></details>
<details><summary>scores.each modifies scores while this argument borrows the same value via scores. Pass a copy with .clone() <span>— e457_retain_callback.k</span></summary><div class="inner">
<div class="code"><pre class="k">scores: list[int] = {1, 2, 3}

fun reset(p: *int) {
    scores.clear()
}

fun main() {
    scores
        .retain(p -&gt; p &gt; 0)
        .each(reset)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:8:5: error: scores.each modifies scores while this argument borrows the same value via scores. Pass a copy with .clone()
        scores
        ^</pre></div>
</div></details>
<details><summary>map creates a new list. Store the result with x := xp.where(...).map(...). Use retain(...).each(...) to modify the original list. <span>— e458_retain_hint.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xp: list[int] = {5, 10, 20}
    xp
        .where(p -&gt; p &gt;= 10)
        .map(p -&gt; p * 2)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:13: error: map creates a new list. Store the result with x := xp.where(...).map(...). Use retain(...).each(...) to modify the original list.
            .map(p -&gt; p * 2)
                ^</pre></div>
</div></details>
<details><summary>packet was moved by an earlier argument of finish(...) on line 11. Compute the required value before the call <span>— e459_generic_owned_order.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Packet {
    data: string
}

fun length(packet: &amp;Packet) -&gt; int = packet.data.len

fun finish[T](packet: Packet, value: &amp;T) {}

fun main() {
    packet := Packet{data: "abc"}
    finish(packet, length(&amp;packet))
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:11:28: error: packet was moved by an earlier argument of finish(...) on line 11. Compute the required value before the call
        finish(packet, length(&amp;packet))
                               ^</pre></div>
</div></details>
<details><summary>packet was moved by an earlier argument of finish(...) on line 9. Compute the required value before the call <span>— e460_generic_owned_ufcs.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Packet {
    data: string
}

fun finish[T](packet: T, value: int) {}

fun main() {
    packet := Packet{data: "abc"}
    packet.finish(packet.data.len)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:9:19: error: packet was moved by an earlier argument of finish(...) on line 9. Compute the required value before the call
        packet.finish(packet.data.len)
                      ^</pre></div>
</div></details>
<details><summary>items was moved by an earlier argument of submit(...) on line 5. Compute the required value before the call <span>— e461_generic_owned_named.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun submit[T](count: int, data: T) {}

fun main() {
    items: list[int] = {4, 5, 6}
    submit(data: items, count: items.len)
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:5:32: error: items was moved by an earlier argument of submit(...) on line 5. Compute the required value before the call
        submit(data: items, count: items.len)
                                   ^</pre></div>
</div></details>
<details><summary>std:db: Row.data must be int, string, bool, f64 or db.Blob <span>— e462_db_fake_blob.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:db"

struct Blob {
    bytes: string
}

struct Row {
    id: int
    data: Blob
}

struct Archive {
    files: db.Table[Row]
}

fun main() -&gt; void or string {
    archive: Archive = db.open(db.Config{storage: db.Storage.Memory})?
    return archive.close()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:17:27: error: std:db: Row.data must be int, string, bool, f64 or db.Blob
        archive: Archive = db.open(db.Config{storage: db.Storage.Memory})?
                              ^
example.k:18:25: error: std:db: Row.data must be int, string, bool, f64 or db.Blob
        return archive.close()
                            ^
example.k:17:27: error: open[S = Archive]: std:db: Row.data must be int, string, bool, f64 or db.Blob
        archive: Archive = db.open(db.Config{storage: db.Storage.Memory})?
                              ^
  see: std:db.k:338:5
        attach(*game, &amp;link, true)?
        ^
example.k:18:25: error: close[S = Archive]: std:db: Row.data must be int, string, bool, f64 or db.Blob
        return archive.close()
                            ^
  see: std:db.k:359:13
        link := source(game)?
                ^</pre></div>
</div></details>
<details><summary>expected db.Column[Row, string], found db.Column[Row, db.Blob] <span>— e463_db_blob_text.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:db"

struct Row {
    id: int
    data: db.Blob
}

struct Archive {
    files: db.Table[Row]
}

fun main() -&gt; void or string {
    archive: Archive = db.open(db.Config{storage: db.Storage.Memory})?
    _ = archive.files
        .where(f -&gt; f.data == "text")
        .count()?
    return archive.close()
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:15:23: error: expected db.Column[Row, string], found db.Column[Row, db.Blob]
            .where(f -&gt; f.data == "text")
                          ^</pre></div>
</div></details>
<details><summary>this operation requires integers, got f64 <span>— e464_float_update.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    x := 5.5
    x %= 2.0
    x &amp;= 2.0
    x |= 2.0
    x ^= 2.0
    x = x % 2.0
}</pre></div>
<div class="box err"><div class="h">Compile error</div><pre>example.k:3:5: error: this operation requires integers, got f64
        x %= 2.0
        ^
example.k:4:5: error: this operation requires integers, got f64
        x &amp;= 2.0
        ^
example.k:5:5: error: this operation requires integers, got f64
        x |= 2.0
        ^
example.k:6:5: error: this operation requires integers, got f64
        x ^= 2.0
        ^
example.k:7:11: error: this operation requires integers, got f64
        x = x % 2.0
              ^</pre></div>
</div></details>
</div>
