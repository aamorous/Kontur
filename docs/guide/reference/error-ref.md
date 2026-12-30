## Ошибки компилятора

[Открыть в интерактивной книге](https://aamorous.github.io/kontur-lang/#error-ref)

Здесь собраны короткие программы и сообщения компилятора при их проверке. Ошибки — по-русски, с местом и подсказкой, как исправить.

<div class="err-list">
<details><summary>a уже забран в b (строка 4); если a ещё нужен — b := a.clone() <span>— e01_use_after_move.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: list[int] = {}
    a.push(1)
    b := a
    a.push(2)
    b.push(3)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:5: ошибка: a уже забран в b (строка 4); если a ещё нужен — b := a.clone()
        a.push(2)
        ^</pre></div>
</div></details>

<details><summary>a забран внутри цикла и не получил нового значения до следующего круга <span>— e02_move_in_loop.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun keep(xs: list[int]) {}

fun main() {
    a: list[int] = {}
    for i in 0..3 {
        keep(a)
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:14: ошибка: a забран внутри цикла и не получил нового значения до следующего круга
            keep(a)
                 ^</pre></div>
</div></details>

<details><summary>s уже забран в keep(...) (строка 6): там xs: list[int]; если s ещё нужен — передайте s.clone() <span>— e03_maybe_moved.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun keep(xs: list[int]) {}

fun main() {
    s: list[int] = {}
    if true {
        keep(s)
    }
    s.push(1)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:5: ошибка: s уже забран в keep(...) (строка 6): там xs: list[int]; если s ещё нужен — передайте s.clone()
        s.push(1)
        ^</pre></div>
</div></details>

<details><summary>b.items нельзя менять: b — параметр только для чтения (b: *Box — чтобы менять) <span>— e04_read_param.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Box {
    items: list[int]
}

fun add(b: &amp;Box) {
    b.items.push(1)
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:7: ошибка: b.items нельзя менять: b — параметр только для чтения (b: *Box — чтобы менять)
        b.items.push(1)
          ^</pre></div>
</div></details>

<details><summary>строки не складываются через «+»: это скрытое выделение памяти; "{a}{b}" или s.push(x) <span>— e05_string_plus.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: string = "a"
    b: string = "b"
    c := a + b
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:12: ошибка: строки не складываются через «+»: это скрытое выделение памяти; "{a}{b}" или s.push(x)
        c := a + b
               ^</pre></div>
</div></details>

<details><summary>clear_all меняет xs: передайте *xs <span>— e07_need_amp.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun clear_all(xs: *list[int]) {
    xs.clear()
}

fun main() {
    xs: list[int] = {}
    clear_all(xs)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:15: ошибка: clear_all меняет xs: передайте *xs
        clear_all(xs)
                  ^</pre></div>
</div></details>

<details><summary>часть значения нельзя забрать: копия — .clone(), или забрать с пустым на месте — .take() <span>— e08_take_part.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Wire {
    path: list[int]
}

fun main() {
    w: Wire = {}
    p := w.path
    p.push(1)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:12: ошибка: часть значения нельзя забрать: копия — .clone(), или забрать с пустым на месте — .take()
        p := w.path
               ^</pre></div>
</div></details>

<details><summary>процедура sign должна вернуть int на каждом пути (нет return в конце) <span>— e09_no_return.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun sign(x: int) -&gt; int {
    if x &gt; 0 {
        return 1
    }
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:5: ошибка: процедура sign должна вернуть int на каждом пути (нет return в конце)
    fun sign(x: int) -&gt; int {
        ^</pre></div>
</div></details>

<details><summary>разные типы: int и f32 (приведение — int(x), f32(x) ...) <span>— e10_types.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: int = 1
    b: f32 = 2.5
    c := a + b
    s: string = 5
    nope(1)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:12: ошибка: разные типы: int и f32 (приведение — int(x), f32(x) ...)
        c := a + b
               ^
пример.k:5:17: ошибка: нужен string, а здесь int
        s: string = 5
                    ^
пример.k:6:5: ошибка: нет такой процедуры: nope
        nope(1)
        ^</pre></div>
</div></details>

<details><summary>результат проигнорирован: используйте switch с ok/fail, or, передайте значение или явно отбросьте через _ = ... <span>— e11_ignored_error.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun save(path: &amp;string) -&gt; void or string {
    if path.len == 0 {
        return fail "пустой путь"
    }
    return ok
}

fun main() {
    save("a.txt")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:9: ошибка: результат проигнорирован: используйте switch с ok/fail, or, передайте значение или явно отбросьте через _ = ...
        save("a.txt")
            ^</pre></div>
</div></details>

<details><summary>результат result не обработан: используйте switch с ok/fail, or, передайте значение или явно отбросьте через _ <span>— e12_error_not_checked.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun parse(s: &amp;string) -&gt; int or string {
    return ok 1
}

fun twice(s: &amp;string) -&gt; int {
    result := parse(s)
    return 2
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:20: ошибка: результат result не обработан: используйте switch с ok/fail, or, передайте значение или явно отбросьте через _
        result := parse(s)
                       ^</pre></div>
</div></details>

<details><summary>нужен int or string, а здесь int. Для успеха пишите «return ok значение» <span>— e13_return_needs_error.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun parse(s: &amp;string) -&gt; int or string {
    return 1
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:12: ошибка: нужен int or string, а здесь int. Для успеха пишите «return ok значение»
        return 1
               ^</pre></div>
</div></details>

<details><summary>nil удалён: успех — ok значение, ошибка — fail ошибка, отсутствие значения — none у T? <span>— e14_nil_not_a_value.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun parse(s: &amp;string) -&gt; int or string {
    return nil
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:12: ошибка: nil удалён: успех — ok значение, ошибка — fail ошибка, отсутствие значения — none у T?
        return nil
               ^</pre></div>
</div></details>

<details><summary>none — для T? (значение или ничего), а здесь нужен int <span>— e15_none_nil.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    x: int = none
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:14: ошибка: none — для T? (значение или ничего), а здесь нужен int
        x: int = none
                 ^
пример.k:2:14: ошибка: нужен int, а здесь int?
        x: int = none
                 ^</pre></div>
</div></details>

<details><summary>try больше нет: value := f()?; результат процедуры — T or E <span>— e16_no_try.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun positive(x: int) -&gt; bool or string {
    return ok (x &gt; 0)
}

fun check(x: int) -&gt; bool or string {
    a := try positive(x)
    return ok a
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:10: ошибка: try больше нет: value := f()?; результат процедуры — T or E
        a := try positive(x)
             ^</pre></div>
</div></details>

<details><summary>v смотрел бы на значение, которое освободится в конце строки; своя копия — string(make()).clone() <span>— e17_view_of_temp.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun make() -&gt; string {
    s: string = "абв"
    s.push("где")
    return s
}

fun main() {
    v := &amp;string(make())          // вид, а не своя строка
    fmt.print("{}\n", v)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:10:17: ошибка: v смотрел бы на значение, которое освободится в конце строки; своя копия — string(make()).clone()
        v := &amp;string(make())          // вид, а не своя строка
                    ^</pre></div>
</div></details>

<details><summary>xs меняется, пока по xs идёт цикл (строка 8): добавить, убрать или заменить во время обхода нельзя — то, что цикл сейчас читает, переехало бы или освободилось; соберите изменения и примените после цикла <span>— e18_change_while_walking.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:9: ошибка: xs меняется, пока по xs идёт цикл (строка 8): добавить, убрать или заменить во время обхода нельзя — то, что цикл сейчас читает, переехало бы или освободилось; соберите изменения и примените после цикла
            xs.push({name: "b"})
            ^</pre></div>
</div></details>

<details><summary>s меняется, а v (строка 5) смотрит на неё и используется дальше (строка 7); возьмите копию: v := string(s).clone(), или закончите с v раньше <span>— e21_view_then_change.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    s: string = "схема"
    v := &amp;string(s)               // вид на s, без копии
    s.push(" 1")
    fmt.print("{}\n", v)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:5: ошибка: s меняется, а v (строка 5) смотрит на неё и используется дальше (строка 7); возьмите копию: v := string(s).clone(), или закончите с v раньше
        s.push(" 1")
        ^</pre></div>
</div></details>

<details><summary>s меняется, а v (строка 5) смотрит на неё и используется дальше (строка 7); возьмите копию: v := string(s).clone(), или закончите с v раньше <span>— e22_view_in_loop.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    s: string = "схема"
    v := &amp;string(s)               // вид на s, без копии
    for i in 0..3 {
        fmt.print("{}\n", v)
        s.push("!")
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:9: ошибка: s меняется, а v (строка 5) смотрит на неё и используется дальше (строка 7); возьмите копию: v := string(s).clone(), или закончите с v раньше
            s.push("!")
            ^</pre></div>
</div></details>

<details><summary>temp меняется, а t (строка 6) смотрит на неё и используется дальше (строка 8); возьмите копию: t := "{one}".clone(), или закончите с t раньше <span>— e25_temp_reset.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"
import "std:temp"

fun main() {
    one := 1
    t := &amp;"{one}"
    temp.reset()
    fmt.print("{}\n", t)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:15: ошибка: temp меняется, а t (строка 6) смотрит на неё и используется дальше (строка 8); возьмите копию: t := "{one}".clone(), или закончите с t раньше
        temp.reset()
                  ^</pre></div>
</div></details>

<details><summary>v живёт дольше, чем s, на которую он смотрит (она освободится раньше); своя копия — s.clone() <span>— e26_view_outlives.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:13: ошибка: v живёт дольше, чем s, на которую он смотрит (она освободится раньше); своя копия — s.clone()
            v = s
                ^</pre></div>
</div></details>

<details><summary>xs[...].name меняется, пока по xs идёт цикл (строка 10): элемент, который сейчас читают, меняют через него самого — for x in *xs { x.name = ... }; или соберите изменения и примените после цикла <span>— e28_walk_read_change_element.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:11:25: ошибка: xs[...].name меняется, пока по xs идёт цикл (строка 10): элемент, который сейчас читают, меняют через него самого — for x in *xs { x.name = ... }; или соберите изменения и примените после цикла
            xs[0].name = "b"
                            ^</pre></div>
</div></details>

<details><summary>s меняется, а v (строка 5) смотрит на неё и используется дальше (строка 8); возьмите копию: v := string(s).clone(), или закончите с v раньше <span>— e31_defer_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    s: string = "схема"
    v := &amp;string(s)               // вид на s, без копии
    defer fmt.print("{}\n", v)
    s.push(" 1")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:5: ошибка: s меняется, а v (строка 5) смотрит на неё и используется дальше (строка 8); возьмите копию: v := string(s).clone(), или закончите с v раньше
        s.push(" 1")
        ^</pre></div>
</div></details>

<details><summary>деление на ноль <span>— e32_div_zero_const.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

const ZERO = 0

fun main() {
    x: int = 10
    fmt.print("{}\n", x % 0)
    x /= ZERO
    x %= 3 - 3
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:25: ошибка: деление на ноль
        fmt.print("{}\n", x % 0)
                            ^
пример.k:8:5: ошибка: деление на ноль
        x /= ZERO
        ^
пример.k:9:5: ошибка: деление на ноль
        x %= 3 - 3
        ^</pre></div>
</div></details>

<details><summary>вычисление константы: значение переменной не известно при сборке (начато в пример.k:3) <span>— e34_array_size.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    n: int = 4
    xs: int[n * 2] = {}
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:13: ошибка: вычисление константы: значение переменной не известно при сборке (начато в пример.k:3)
        xs: int[n * 2] = {}
                ^</pre></div>
</div></details>

<details><summary>ожидался тип, а не число <span>— e35_size_not_type.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[2 * 3] = {}
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:16: ошибка: ожидался тип, а не число
        xs: list[2 * 3] = {}
                   ^</pre></div>
</div></details>

<details><summary>нет такого имени: m — может, n? <span>— e36_format_name.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    n := 1
    fmt.println("{m}")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:19: ошибка: нет такого имени: m — может, n?
        fmt.println("{m}")
                      ^</pre></div>
</div></details>

<details><summary>в строке формата «{» без «}» (сама скобка — «{{») <span>— e38_format_open.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    fmt.println("a { b")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:17: ошибка: в строке формата «{» без «}» (сама скобка — «{{»)
        fmt.println("a { b")
                    ^</pre></div>
</div></details>

<details><summary>s меняется, а w (строка 5) смотрит на неё и используется дальше (строка 7); возьмите копию: w := s[0..10].clone(), или закончите с w раньше <span>— e39_slice_then_change.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    s: string = "схема 1"
    w := &amp;s[0..10]             // кусок — вид
    s.push("!")
    fmt.println("{w}")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:5: ошибка: s меняется, а w (строка 5) смотрит на неё и используется дальше (строка 7); возьмите копию: w := s[0..10].clone(), или закончите с w раньше
        s.push("!")
        ^</pre></div>
</div></details>

<details><summary>'п' (код 1087) не помещается в u8: в UTF-8 это несколько байт; сравнивайте с int (decode) или со строкой "п" <span>— e40_char_in_u8.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    s: string = "пуск"
    fmt.println("{s[0] == 'п'}")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:27: ошибка: 'п' (код 1087) не помещается в u8: в UTF-8 это несколько байт; сравнивайте с int (decode) или со строкой "п"
        fmt.println("{s[0] == 'п'}")
                              ^</pre></div>
</div></details>

<details><summary>256 не помещается в u8 <span>— e41_literal_fits.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    b: u8 = 256
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:13: ошибка: 256 не помещается в u8
        b: u8 = 256
                ^</pre></div>
</div></details>

<details><summary>вызов C-функции strlen (или @safe extern fun, если она безопасна) — только внутри unsafe { ... }: компилятор тут не может проверить память <span>— e46_c_needs_unsafe.k</span></summary><div class="inner">
<div class="box note"><div class="h">Нативная среда</div><pre>Нужен нативный импорт string.h, чтобы проверить именно ограничение unsafe.</pre></div>
<div class="code"><pre class="k">import "string.h"
import "std:temp"

extern fun strlen(s: ptr[u8]) -&gt; u64

fun main() {
    n := strlen(temp.cstr("abc"))
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:16: ошибка: вызов C-функции strlen (или @safe extern fun, если она безопасна) — только внутри unsafe { ... }: компилятор тут не может проверить память
        n := strlen(temp.cstr("abc"))
                   ^</pre></div>
</div></details>

<details><summary>p[i] — память по указателю — только внутри unsafe { ... }: компилятор тут не может проверить память <span>— e47_ptr_needs_unsafe.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun first(p: ptr[u8]) -&gt; u8 {
    return p[0]
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:13: ошибка: p[i] — память по указателю — только внутри unsafe { ... }: компилятор тут не может проверить память
        return p[0]
                ^</pre></div>
</div></details>

<details><summary>у C-функции параметр — число, bool, enum или ptr[T], а здесь &amp;string (строку в C: temp.cstr(s)) <span>— e48_extern_string.k</span></summary><div class="inner">
<div class="code"><pre class="k">extern fun puts(s: &amp;string) -&gt; i32

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:17: ошибка: у C-функции параметр — число, bool, enum или ptr[T], а здесь &amp;string (строку в C: temp.cstr(s))
    extern fun puts(s: &amp;string) -&gt; i32
                    ^</pre></div>
</div></details>

<details><summary>addr(x) — только внутри unsafe { ... }: компилятор тут не может проверить память <span>— e49_addr_needs_unsafe.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    x: int = 1
    p := addr(x)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:14: ошибка: addr(x) — только внутри unsafe { ... }: компилятор тут не может проверить память
        p := addr(x)
                 ^</pre></div>
</div></details>

<details><summary>total[T = Line]: нет такой процедуры: area <span>— e50_generic_missing_proc.k</span></summary><div class="inner">
<p>Обобщённая процедура: тело проверяется для T, с которым её вызвали, — ошибка сначала на месте вызова, потом в теле.</p>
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:10: ошибка: total[T = Line]: нет такой процедуры: area
        x := total(&amp;ls)
             ^
  там: пример.k:8:14
            t += area(x)
                 ^</pre></div>
</div></details>

<details><summary>max[T = P]: P сравнивают только на == и != <span>— e51_generic_body.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:10: ошибка: max[T = P]: P сравнивают только на == и !=
        m := max(a, b)
             ^
  там: пример.k:6:14
        return a &gt; b ? a : b
                 ^</pre></div>
</div></details>

<details><summary>объявление начинается с ключевого слова: fun area ... <span>— e52_no_inter.k</span></summary><div class="inner">
<p>inter нет: одно имя — для разных типов, обобщения принимают любой тип ([T: has area] — что у T должно быть).</p>
<div class="code"><pre class="k">Shape inter {
    area fun(s: &amp;Self) f64
}

fun total[T: Shape](xs: &amp;list[T]) -&gt; f64 {
    return 0
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:5: ошибка: объявление начинается с ключевого слова: fun area ...
        area fun(s: &amp;Self) f64
        ^
пример.k:1:7: ошибка: inter нет: обобщённая процедура принимает любой тип (тело проверяется для каждого), одно имя — для разных типов: fun area(r: Rect), fun area(c: Circle); разные типы в одном — union
    Shape inter {
          ^
пример.k:5:14: ошибка: после «T:» — что у него должно быть: [T: has area] (поле или процедура area(x: T)); inter нет — тело проверяется для каждого типа
    fun total[T: Shape](xs: &amp;list[T]) -&gt; f64 {
                 ^</pre></div>
</div></details>

<details><summary>Stack — обобщённая: Stack[тип] <span>— e53_generic_needs_args.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Stack[T] {
    items: list[T]
}

fun main() {
    s: Stack = {}
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:8: ошибка: Stack — обобщённая: Stack[тип]
        s: Stack = {}
           ^</pre></div>
</div></details>

<details><summary>switch по U: нет case B (или default; не все нарочно — part switch) <span>— e54_union_missing_case.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct A {
    x: int
}
struct B {
    y: int
}
union U {
    A,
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:13:5: ошибка: switch по U: нет case B (или default; не все нарочно — part switch)
        switch v in u {
        ^</pre></div>
</div></details>

<details><summary>s меняется внутри case, который читает его вариант (строка 17): вариант мог бы смениться, и v смотрел бы на чужое; меняйте после switch (или через switch v in *x) <span>— e55_union_change_in_case.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

struct Label {
    text: string
}
struct Rect {
    w: f64
}
union Shape {
    Rect,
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:18:23: ошибка: s меняется внутри case, который читает его вариант (строка 17): вариант мог бы смениться, и v смотрел бы на чужое; меняйте после switch (или через switch v in *x)
            s = Rect{w: 1}
                          ^</pre></div>
</div></details>

<details><summary>нужен U, а здесь int <span>— e56_union_wrong_value.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct A {
    x: int
}
struct B {
    y: int
}
union U {
    A,
    B
}

fun main() {
    u: U = 5
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:13:12: ошибка: нужен U, а здесь int
        u: U = 5
               ^</pre></div>
</div></details>

<details><summary>link не нужен: import "x.h" (рядом x.c — соберётся сам, библиотека — подключится сама) или import "x.c" <span>— e57_link_gone.k</span></summary><div class="inner">
<div class="code"><pre class="k">link "m"

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:1: ошибка: link не нужен: import "x.h" (рядом x.c — соберётся сам, библиотека — подключится сама) или import "x.c"
    link "m"
    ^</pre></div>
</div></details>

<details><summary>нужен B_Error, а здесь A_Error <span>— e58_error_union_mismatch.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:19:21: ошибка: нужен B_Error, а здесь A_Error
            return fail err
                        ^</pre></div>
</div></details>

<details><summary>нужен E, а здесь &amp;string <span>— e59_text_error_in_union.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Bad {}
union E {
    Bad
}

fun f() -&gt; int or E {
    return fail "плохо"
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:17: ошибка: нужен E, а здесь &amp;string
        return fail "плохо"
                    ^</pre></div>
</div></details>

<details><summary>«int!» больше нет: результат с ошибкой — int or string, успех — ok значение, ошибка — fail ошибка <span>— e60_no_bang.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun open() -&gt; int! {
    return 1
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:18: ошибка: «int!» больше нет: результат с ошибкой — int or string, успех — ok значение, ошибка — fail ошибка
    fun open() -&gt; int! {
                     ^</pre></div>
</div></details>

<details><summary>catch больше нет: switch value in f() { case ok: ... case fail: ... } <span>— e61_no_catch.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun save() -&gt; void or string {
    ok
}

fun main() {
    save() catch {}
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:12: ошибка: catch больше нет: switch value in f() { case ok: ... case fail: ... }
        save() catch {}
               ^</pre></div>
</div></details>

<details><summary>work идёт в поток, а (через bump) берёт глобальную переменную counter (строка 6): два потока — гонка данных; передайте значение аргументом и верните результат <span>— e62_thread_global.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:10: ошибка: work идёт в поток, а (через bump) берёт глобальную переменную counter (строка 6): два потока — гонка данных; передайте значение аргументом и верните результат
        j := thread work(1)
             ^</pre></div>
</div></details>

<details><summary>sum идёт в поток: list[int] передаётся по значению (отдать насовсем), иначе его читали бы два потока: xs: list[int] <span>— e63_thread_shared_list.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:thread"

fun sum(xs: &amp;list[int]) -&gt; int {
    return xs.len
}

fun main() {
    xs: list[int] = {}
    j := thread sum(&amp;xs)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:9: ошибка: sum идёт в поток: list[int] передаётся по значению (отдать насовсем), иначе его читали бы два потока: xs: list[int]
    fun sum(xs: &amp;list[int]) -&gt; int {
            ^</pre></div>
</div></details>

<details><summary>size идёт в поток: &amp;string смотрит на чужую память (заимствованный вид &amp;string) <span>— e64_thread_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:thread"

fun size(s: &amp;string) -&gt; int {
    return s.len
}

fun main() {
    s: string = "пуск"
    j := thread size(&amp;s)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:10: ошибка: size идёт в поток: &amp;string смотрит на чужую память (заимствованный вид &amp;string)
        j := thread size(&amp;s)
             ^</pre></div>
</div></details>

<details><summary>grow идёт в поток: *-параметр нельзя (менялось бы из двух потоков); параметр T передаёт значение, а результат — из wait() <span>— e65_thread_mut.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:thread"

fun grow(xs: *list[int]) {
    xs.push(1)
}

fun main() {
    xs: list[int] = {}
    j := thread grow(*xs)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:10: ошибка: grow идёт в поток: *-параметр нельзя (менялось бы из двух потоков); параметр T передаёт значение, а результат — из wait()
    fun grow(xs: *list[int]) {
             ^</pre></div>
</div></details>

<details><summary>list[thread[int]] не скопировать: в нём поток (thread), а его ждут один раз <span>— e66_thread_clone.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:thread"

fun one() -&gt; int {
    return 1
}

fun main() {
    ts: list[thread[int]] = {}
    ts.push(thread one())
    copy := ts.clone()
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:10:21: ошибка: list[thread[int]] не скопировать: в нём поток (thread), а его ждут один раз
        copy := ts.clone()
                        ^</pre></div>
</div></details>

<details><summary>«=&gt;» нет: используйте «= выражение» или «{ return ... }» <span>— e67_no_arrow.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun twice(x: int) -&gt; int =&gt; x * 2

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:26: ошибка: «=&gt;» нет: используйте «= выражение» или «{ return ... }»
    fun twice(x: int) -&gt; int =&gt; x * 2
                             ^</pre></div>
</div></details>

<details><summary>fmt не подключён: import "std:fmt" <span>— e68_not_imported.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    fmt.println("привет")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:5: ошибка: fmt не подключён: import "std:fmt"
        fmt.println("привет")
        ^</pre></div>
</div></details>

<details><summary>стандартный — через std: import "std:fmt" <span>— e69_std_needs_prefix.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "fmt"

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:1: ошибка: стандартный — через std: import "std:fmt"
    import "fmt"
    ^</pre></div>
</div></details>

<details><summary>результат work (int) пропал бы: h := task work(...), потом h.wait() <span>— e70_task_result.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun work(x: int) -&gt; int {
    return x
}

fun main() {
    task work(1)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:5: ошибка: результат work (int) пропал бы: h := task work(...), потом h.wait()
        task work(1)
        ^</pre></div>
</div></details>

<details><summary>go нет — задача запускается так: task f(x) <span>— e71_no_go.k</span></summary><div class="inner">
<p>Задача запускается словом task (go нет).</p>
<div class="code"><pre class="k">fun f() {}

fun main() {
    go f()
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:5: ошибка: go нет — задача запускается так: task f(x)
        go f()
        ^</pre></div>
</div></details>

<details><summary>work идёт в задачу, а берёт глобальную переменную seen (строка 4): два потока — гонка данных; передайте значение аргументом и верните результат <span>— e72_task_global.k</span></summary><div class="inner">
<div class="code"><pre class="k">seen: int = 0

fun work(x: int) {
    seen = x
}

fun main() {
    task work(1)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:5: ошибка: work идёт в задачу, а берёт глобальную переменную seen (строка 4): два потока — гонка данных; передайте значение аргументом и верните результат
        task work(1)
        ^</pre></div>
</div></details>

<details><summary>task.channel больше нет: chan[T](n) — канал на n значений, тип в [ ] <span>— e73_channel_type.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    ch := task.channel(4)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:16: ошибка: task.channel больше нет: chan[T](n) — канал на n значений, тип в [ ]
        ch := task.channel(4)
                   ^</pre></div>
</div></details>

<details><summary>в select отправляют переменную (оно уйдёт, только если выбран этот case), а здесь временное значение: x := ...; case ch.send(x) <span>— e74_select_send_temp.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:22: ошибка: в select отправляют переменную (оно уйдёт, только если выбран этот case), а здесь временное значение: x := ...; case ch.send(x)
        case ch.send(name()):
                         ^</pre></div>
</div></details>

<details><summary>case в select — канал: x := ch.recv() или ch.send(v) <span>— e75_select_not_channel.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {}
    select {
    case x := xs.pop():
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:21: ошибка: case в select — канал: x := ch.recv() или ch.send(v)
        case x := xs.pop():
                        ^</pre></div>
</div></details>

<details><summary>m меняется, а v (строка 6) смотрит на неё и используется дальше (строка 8); возьмите копию: v := string(m["a"]).clone(), или закончите с v раньше <span>— e77_map_view_then_put.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    m: map[string, string] = {}
    m["a"] = "один"
    v := &amp;string(m["a"])
    m["b"] = "два"
    fmt.println("{v}")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:19: ошибка: m меняется, а v (строка 6) смотрит на неё и используется дальше (строка 8); возьмите копию: v := string(m["a"]).clone(), или закончите с v раньше
        m["b"] = "два"
                      ^
пример.k:7:19: ошибка: m[...] меняется, а v (строка 6) смотрит на неё и используется дальше (строка 8); возьмите копию: v := string(m["a"]).clone(), или закончите с v раньше
        m["b"] = "два"
                      ^</pre></div>
</div></details>

<details><summary>get смотрит на значение, а не копирует, а list[int] владеет памятью: if v := &amp;m.get(k) { ... } (смотрит), m.get(k)?.поле, копия — m[k].clone() (вынуть — m.remove(k)) <span>— e78_map_get_owning.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, list[int]] = {}
    s := m.get(1)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:15: ошибка: get смотрит на значение, а не копирует, а list[int] владеет памятью: if v := &amp;m.get(k) { ... } (смотрит), m.get(k)?.поле, копия — m[k].clone() (вынуть — m.remove(k))
        s := m.get(1)
                  ^</pre></div>
</div></details>

<details><summary>m меняется, пока по m идёт цикл (строка 4): новый ключ мог бы переложить map, и цикл читал бы чужое; соберите изменения и примените после цикла (значение того же ключа — через for k, &amp;v in m) <span>— e79_map_change_in_loop.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[string, int] = {}
    m["a"] = 1
    for k, v in &amp;m {
        m["b"] = v
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:19: ошибка: m меняется, пока по m идёт цикл (строка 4): новый ключ мог бы переложить map, и цикл читал бы чужое; соберите изменения и примените после цикла (значение того же ключа — через for k, &amp;v in m)
            m["b"] = v
                      ^
пример.k:5:19: ошибка: m[...] меняется, пока по m идёт цикл (строка 4): новый ключ мог бы переложить map, и цикл читал бы чужое; соберите изменения и примените после цикла (значение того же ключа — через for k, &amp;v in m)
            m["b"] = v
                      ^</pre></div>
</div></details>

<details><summary>new(T) — только внутри unsafe { ... }: компилятор тут не может проверить память <span>— e80_new_needs_unsafe.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Node {
    v: int
}

fun main() {
    p := new(Node)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:13: ошибка: new(T) — только внутри unsafe { ... }: компилятор тут не может проверить память
        p := new(Node)
                ^</pre></div>
</div></details>

<details><summary>{x:.2} — знаков после точки — у дробных, а здесь int <span>— e81_format_spec_type.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    n := 5
    f := 2.5
    fmt.println("{n:.2} {f:x}")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:19: ошибка: {x:.2} — знаков после точки — у дробных, а здесь int
        fmt.println("{n:.2} {f:x}")
                      ^
пример.k:6:26: ошибка: {x:x} — у целых, а здесь f64
        fmt.println("{n:.2} {f:x}")
                             ^</pre></div>
</div></details>

<details><summary>@test — процедура без параметров с результатом void или void or string: @test fun sum() { ... } <span>— e82_test_signature.k</span></summary><div class="inner">
<p>@test: no parameters, nothing or an error returned.</p>
<div class="code"><pre class="k">@test fun sum(a: int) -&gt; int {
    return a
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:11: ошибка: @test — процедура без параметров с результатом void или void or string: @test fun sum() { ... }
    @test fun sum(a: int) -&gt; int {
              ^
пример.k:1:1: ошибка: нет процедуры main
    @test fun sum(a: int) -&gt; int {
    ^</pre></div>
</div></details>

<details><summary>void не бывает частью нескольких значений <span>— e83_results_no_brackets.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun invalid() -&gt; (int, void) or string {
    return fail "не бывает значения void внутри кортежа"
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:24: ошибка: void не бывает частью нескольких значений
    fun invalid() -&gt; (int, void) or string {
                           ^</pre></div>
</div></details>

<details><summary>встроенный тип error удалён: результат — T or E, текстовая ошибка — string, возврат ошибки — fail значение <span>— e84_error_type_is_err.k</span></summary><div class="inner">
<p>Специальные типы err/error удалены: ошибка — обычные данные справа от or.</p>
<div class="code"><pre class="k">fun save(path: &amp;string) -&gt; error {
    return "нет пути"
}

fun legacy() -&gt; err {
    return "нет пути"
}

fun main() {
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:28: ошибка: встроенный тип error удалён: результат — T or E, текстовая ошибка — string, возврат ошибки — fail значение
    fun save(path: &amp;string) -&gt; error {
                               ^
пример.k:5:17: ошибка: встроенный тип err удалён: результат — T or E, текстовая ошибка — string, возврат ошибки — fail значение
    fun legacy() -&gt; err {
                    ^
пример.k:2:12: ошибка: нужен int, а здесь &amp;string
        return "нет пути"
               ^
пример.k:6:12: ошибка: нужен int, а здесь &amp;string
        return "нет пути"
               ^</pre></div>
</div></details>

<details><summary>p меняется, пока e смотрит в него (строка 8): добавление или удаление могли бы переложить элементы, и e смотрел бы на чужое; меняйте после if (через e — можно) <span>— e85_pool_changed_while_held.k</span></summary><div class="inner">
<p>Пока e смотрит в pool, pool не меняется: add мог бы переложить элементы, и e смотрел бы на старую память.</p>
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:9: ошибка: p меняется, пока e смотрит в него (строка 8): добавление или удаление могли бы переложить элементы, и e смотрел бы на чужое; меняйте после if (через e — можно)
            p.add({hp: 2})
            ^</pre></div>
</div></details>

<details><summary>нужна ручка handle[B], а здесь handle[A] <span>— e86_pool_wrong_handle.k</span></summary><div class="inner">
<p>Ручка одного pool[T] к другому T не подходит.</p>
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:16: ошибка: нужна ручка handle[B], а здесь handle[A]
        _ = bs.has(h)
                   ^</pre></div>
</div></details>

<details><summary>json.encode, поле m: у json ключи — строки: map[string, V], а здесь map[int, bool] <span>— e87_json_types.k</span></summary><div class="inner">
<p>json — для чисел, bool, строк, перечислений, структур, списков, массивов, map[string, V], T?; ключи map — строки; decode меняет x — через &amp;x.</p>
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:21: ошибка: json.encode, поле m: у json ключи — строки: map[string, V], а здесь map[int, bool]
        _ = json.encode(a)
                        ^
пример.k:10:11: ошибка: в строке формата {} 1, а значений 0
        s := &amp;"{}"
              ^
пример.k:11:25: ошибка: json.decode меняет x: json.decode(текст, *x)
        e := json.decode(s, a)
                            ^</pre></div>
</div></details>

<details><summary>с set[Button] — Button или такой же set, а здесь Mode <span>— e88_set_vec_errors.k</span></summary><div class="inner">
<p>Ошибки set и векторов — при компиляции.</p>
<div class="code"><pre class="k">enum Button {
    Left,
    Jump
}
enum Mode {
    A,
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:5: ошибка: с set[Button] — Button или такой же set, а здесь Mode
        s += Mode.A
        ^
пример.k:15:12: ошибка: с vec2 — vec2 или f32, а здесь vec2 и vec3
        x := v + w
               ^
пример.k:16:12: ошибка: у vec2 нет xyz: оси — xy
        y := v.xyz
               ^
пример.k:17:12: ошибка: к вектору прибавляют вектор: v + vec2{...}
        z := v + 1.0
               ^</pre></div>
</div></details>

<details><summary>нет тега jsno — может, json? <span>— e89_tag_syntax.k</span></summary><div class="inner">
<p>Теги проверяет компилятор: ключи — только известные, у каждого — своё.</p>
<div class="code"><pre class="k">struct Bad {
    a: int `jsno:"a"`
    b: int `json:"b,omitzero"`
    c: int `json:c`
    d: int `json:"d"` `json:"e"`
    f: int `pg:"a,b"`
    g: int `yaml:"g"`
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:12: ошибка: нет тега jsno — может, json?
        a: int `jsno:"a"`
               ^
пример.k:3:12: ошибка: у тега json нет «omitzero»: есть имя, omitempty и "-"
        b: int `json:"b,omitzero"`
               ^
пример.k:4:12: ошибка: тег — ключ:"значение", а здесь «json:c»: `json:"name"`
        c: int `json:c`
               ^
пример.k:5:23: ошибка: тег json уже есть у этого поля
        d: int `json:"d"` `json:"e"`
                          ^
пример.k:6:12: ошибка: нет тега pg: компилятор знает json
        f: int `pg:"a,b"`
               ^
пример.k:7:12: ошибка: нет тега yaml: компилятор знает json
        g: int `yaml:"g"`
               ^</pre></div>
</div></details>

<details><summary>поле kind: omitempty — для чисел, bool, string, list, map, set и T? (у Kind нет «пусто») <span>— e90_tag_check.k</span></summary><div class="inner">
<p>Что тегу не подходит по типу поля — и опечатки в именах: компилятор подскажет.</p>
<div class="code"><pre class="k">enum Kind {
    A,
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:17: ошибка: поле kind: omitempty — для чисел, bool, string, list, map, set и T? (у Kind нет «пусто»)
        kind: Kind  `json:",omitempty"`
                    ^
пример.k:8:5: ошибка: в json у hp и name одно имя «name»
        name: string
        ^
пример.k:13:9: ошибка: нет такого имени: player — может, playr?
        _ = player
            ^
пример.k:14:8: ошибка: нет такого типа: Plyer — может, Player?
        p: Plyer = {}
           ^
пример.k:15:8: ошибка: нет такого типа: itn — может, int?
        n: itn = 0
           ^
пример.k:16:15: ошибка: у Player нет поля hpp — может, hp?
        _ = playr.hpp
                  ^</pre></div>
</div></details>

<details><summary>embed.file("путь"): путь — строкой в кавычках (файл читается при сборке) <span>— e92_embed.k</span></summary><div class="inner">
<p>embed.file — путь строкой в кавычках (читается при сборке), файл должен быть.</p>
<div class="code"><pre class="k">import "std:embed"

fun main() {
    p := "x.txt"
    _ = embed.file(p)
    _ = embed.dir("x")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:19: ошибка: embed.file("путь"): путь — строкой в кавычках (файл читается при сборке)
        _ = embed.file(p)
                      ^
пример.k:6:18: ошибка: в embed есть file, shader и program: embed.file("data.bin") — байты файла в программе, embed.shader(paint) — шейдер под эту платформу
        _ = embed.dir("x")
                     ^</pre></div>
</div></details>

<details><summary>other меняется в parallel for, а круги идут на разных ядрах сразу: менять можно только своё — xs[i] (i — переменная цикла), x цикла for x in *xs или sum += (у каждого ядра своя часть суммы) <span>— e93_parallel_for.k</span></summary><div class="inner">
<p>parallel for: что бы мешало ядрам друг другу — ошибка компиляции.</p>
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:18:18: ошибка: other меняется в parallel for, а круги идут на разных ядрах сразу: менять можно только своё — xs[i] (i — переменная цикла), x цикла for x in *xs или sum += (у каждого ядра своя часть суммы)
            other = i
                     ^
пример.k:19:9: ошибка: names меняется в parallel for, а круги идут на разных ядрах сразу: менять можно только своё — names[i] (i — переменная цикла), x цикла for x in *xs или sum += (у каждого ядра своя часть суммы)
            names.push("x")
            ^
пример.k:21:13: ошибка: break из parallel for нельзя: круги идут на разных ядрах сразу (continue — можно)
                break
                ^
пример.k:17:17: ошибка: xs меняется по [i] — и читать его в parallel for можно только по [i]: другие элементы в это время меняют другие ядра
            xs[i] = xs[i + 1]
                    ^
пример.k:28:23: ошибка: sum складывается по частям (+=): внутри parallel for у каждого ядра своя часть — читать её нельзя; полная сумма — после цикла
            fmt.println("{sum}")
                          ^
пример.k:31:18: ошибка: parallel for внутри parallel for: внутренний — обычный for (ядра уже заняты внешним)
            parallel for j in 0..3 {
                     ^
пример.k:38:17: ошибка: return из parallel for нельзя: круги идут на разных ядрах сразу
                    return
                    ^
пример.k:23:13: ошибка: bump в parallel for, а берёт изменяемую глобальную score (строка 6): её делили бы ядра; передайте значение аргументом
            bump()
                ^</pre></div>
</div></details>

<details><summary>? передаёт ошибку string: процедура должна возвращать T or string <span>— e94_or_return.k</span></summary><div class="inner">
<p>?: процедуре должно быть что вернуть.</p>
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:18: ошибка: ? передаёт ошибку string: процедура должна возвращать T or string
        n := num("1")?
                     ^
пример.k:17:18: ошибка: ? передаёт ошибку string: процедура должна возвращать T or string
        n := num("2")?
                     ^
пример.k:22:15: ошибка: результатов несколько: a, b := ...
        a := two()?
                  ^</pre></div>
</div></details>

<details><summary>у задач group есть ошибки, а здесь их никто не смотрит: group { ... }?, или err := group { ... } <span>— e95_group.k</span></summary><div class="inner">
<p>group: ждёт свои задачи — выйти из него раньше нельзя; ошибки задач нужно проверить.</p>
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:5: ошибка: у задач group есть ошибки, а здесь их никто не смотрит: group { ... }?, или err := group { ... }
        group {
        ^
пример.k:13:17: ошибка: break из group нельзя: group сначала дожидается своих задач
                    break
                    ^
пример.k:15:13: ошибка: return из group нельзя: group сначала дожидается своих задач (выйти — после group)
                return
                ^
пример.k:16:10: ошибка: ? передаёт ошибку string: процедура должна возвращать T or string
            }?
             ^
пример.k:18:5: ошибка: check идёт в задачу и возвращает void or string: её ошибку увидит group — group { task check(...) }?; или h := task check(...), потом h.wait()
        task check(2)
        ^</pre></div>
</div></details>

<details><summary>str больше нет: строка — string (своя; заимствованный вид — &amp;string) <span>— e96_no_str.k</span></summary><div class="inner">
<p>Строка одна — string; прежнее короткое имя str удалено.</p>
<div class="code"><pre class="k">struct Box {
    name: str
}

fun main() {
    _ = str("x")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:11: ошибка: str больше нет: строка — string (своя; заимствованный вид — &amp;string)
        name: str
              ^
пример.k:6:9: ошибка: str больше нет: string(x) — вид для чтения, x.clone() — своя копия
        _ = str("x")
            ^</pre></div>
</div></details>

<details><summary>error(...) удалён: ошибка — обычное значение, возвращайте fail "сообщение" или fail value <span>— e97_no_error.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

fun open(path: &amp;string) -&gt; int or string {
    return error("нет файла {path}")
}

fun main() {
    _ = open("a")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:12: ошибка: error(...) удалён: ошибка — обычное значение, возвращайте fail "сообщение" или fail value
        return error("нет файла {path}")
               ^
пример.k:4:17: ошибка: нужен int or string, а здесь int. Для успеха пишите «return ok значение»
        return error("нет файла {path}")
                    ^</pre></div>
</div></details>

<details><summary>эта строка только читается (параметр &amp;string, кусок s[a..b]) — .push нельзя; своя копия: m: string = ..., параметр, который меняют: *string <span>— e98_switch_str.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    s := "a"
    switch s {
    case "a":
        s.push("1")
    case "a":
    case 1:
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:11: ошибка: эта строка только читается (параметр &amp;string, кусок s[a..b]) — .push нельзя; своя копия: m: string = ..., параметр, который меняют: *string
            s.push("1")
              ^
пример.k:6:10: ошибка: case «a» уже есть
        case "a":
             ^
пример.k:7:10: ошибка: case int, а switch по строке
        case 1:
             ^</pre></div>
</div></details>

<details><summary>эта строка только читается (параметр &amp;string, кусок s[a..b]) — .push нельзя; своя копия: m: string = ..., параметр, который меняют: *string <span>— e99_str_readonly.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:7: ошибка: эта строка только читается (параметр &amp;string, кусок s[a..b]) — .push нельзя; своя копия: m: string = ..., параметр, который меняют: *string
        n.push("!")
          ^
пример.k:10:10: ошибка: эта строка только читается (параметр &amp;string, кусок s[a..b]) — .push нельзя; своя копия: m: string = ..., параметр, который меняют: *string
        part.push("ж")
             ^</pre></div>
</div></details>

<details><summary>task.go больше нет: task f(x) — процедура и её аргументы после слова task <span>— e100_task_go.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

fun work(n: int) {}

fun main() {
    task.go(work, 1)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:10: ошибка: task.go больше нет: task f(x) — процедура и её аргументы после слова task
        task.go(work, 1)
             ^</pre></div>
</div></details>

<details><summary>эта строка только читается (параметр &amp;string, кусок s[a..b]) — .push нельзя; своя копия: m: string = ..., параметр, который меняют: *string <span>— e101_str_iter_change.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

fun main() {
    s := "лес"
    for c in &amp;s {
        s.push(c)
    }
    for c in *s {}
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:11: ошибка: эта строка только читается (параметр &amp;string, кусок s[a..b]) — .push нельзя; своя копия: m: string = ..., параметр, который меняют: *string
            s.push(c)
              ^
пример.k:8:5: ошибка: по строке — for c in s (менять строку на месте нельзя: соберите новую)
        for c in *s {}
        ^</pre></div>
</div></details>

<details><summary>часть значения нельзя забрать: копия — .clone(), или забрать с пустым на месте — .take() <span>— e102_box.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:15: ошибка: часть значения нельзя забрать: копия — .clone(), или забрать с пустым на месте — .take()
        n: Node = a
                  ^
пример.k:14:11: ошибка: a уже забран в take(...) (строка 13): там n: box[Node]; если a ещё нужен — передайте a.clone()
        b := &amp;a.name
              ^</pre></div>
</div></details>

<details><summary>нужен fun(int) -&gt; int, а здесь fun(int) -&gt; bool <span>— e103_proc_values.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:30:26: ошибка: нужен fun(int) -&gt; int, а здесь fun(int) -&gt; bool
        h: fun(int) -&gt; int = is_big
                             ^
пример.k:28:20: ошибка: нет такого имени: k — fun(...) { } видит свои параметры и глобальные, а не переменные вокруг: передайте k параметром
            return x + k
                       ^
пример.k:20:18: ошибка: bump в parallel for, а берёт изменяемую глобальную score (строка 6): её делили бы ядра; передайте значение аргументом
            xs[i] = f(i)
                     ^</pre></div>
</div></details>

<details><summary>task — часть языка, подключать не нужно: уберите import "std:task" <span>— e105_task_import.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:task"

fun main() {
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:1: ошибка: task — часть языка, подключать не нужно: уберите import "std:task"
    import "std:task"
    ^</pre></div>
</div></details>

<details><summary>нужен int[3][2], а здесь int[2][3] <span>— e106_array_2d_shape.k</span></summary><div class="inner">
<p>int[2][3] и int[3][2] — разные типы.</p>
<div class="code"><pre class="k">fun main() {
    a: int[2][3] = {}
    b: int[3][2] = a
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:20: ошибка: нужен int[3][2], а здесь int[2][3]
        b: int[3][2] = a
                       ^</pre></div>
</div></details>

<details><summary>mat3 умножают на mat3, vec3 или f32, а здесь mat3 * vec4 <span>— e107_mat_mul.k</span></summary><div class="inner">
<p>mat3 умножают на mat3, vec3 или число — не на vec4.</p>
<div class="code"><pre class="k">fun main() {
    m: mat3 = {}
    v := m * vec4{1, 2, 3, 4}
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:12: ошибка: mat3 умножают на mat3, vec3 или f32, а здесь mat3 * vec4
        v := m * vec4{1, 2, 3, 4}
               ^</pre></div>
</div></details>

<details><summary>результат sq (int) пропал бы: h := task sq(...), потом h.wait() <span>— e108_task_result_lost.k</span></summary><div class="inner">
<p>У задачи с результатом его надо взять: h := task f(x), потом h.wait().</p>
<div class="code"><pre class="k">fun sq(x: int) -&gt; int {
    return x * x
}

fun main() {
    task sq(3)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:5: ошибка: результат sq (int) пропал бы: h := task sq(...), потом h.wait()
        task sq(3)
        ^</pre></div>
</div></details>

<details><summary>b нельзя забрать: это значение mutex — оно остаётся в нём; копия — b.clone(), забрать, оставив пустое, — b.take() <span>— e109_take_from_lock.k</span></summary><div class="inner">
<p>Значение mutex остаётся в нём: забрать — только .take() (пустое на месте) или копию.</p>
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:11:14: ошибка: b нельзя забрать: это значение mutex — оно остаётся в нём; копия — b.clone(), забрать, оставив пустое, — b.take()
            keep(b)
                 ^</pre></div>
</div></details>

<details><summary>switch по Dir: нет case Left (или default; не все нарочно — part switch) <span>— e110_enum_switch.k</span></summary><div class="inner">
<p>switch по перечислению называет все значения — или default, или part switch.</p>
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
        fmt.println("вверх")
    case Down:
        fmt.println("вниз")
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:11:5: ошибка: switch по Dir: нет case Left (или default; не все нарочно — part switch)
        switch d {
        ^</pre></div>
</div></details>

<details><summary>разные типы: Meters и Seconds (приведение — int(x), f32(x) ...) <span>— e111_distinct_mix.k</span></summary><div class="inner">
<p>distinct — свой тип: метры с секундами не складываются без приведения.</p>
<div class="code"><pre class="k">distinct Meters: f64
distinct Seconds: f64

fun main() {
    d: Meters = 1
    t: Seconds = 2
    x := d + t
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:12: ошибка: разные типы: Meters и Seconds (приведение — int(x), f32(x) ...)
        x := d + t
               ^</pre></div>
</div></details>

<details><summary>xs меняется, а part (строка 5) смотрит на неё и используется дальше (строка 7); возьмите копию: part := xs[1..].clone(), или закончите с part раньше <span>— e112_slice_change.k</span></summary><div class="inner">
<p>Пока вид на часть списка нужен, сам список не меняют: push мог бы его переселить.</p>
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    xs: list[int] = {1, 2, 3}
    part := &amp;xs[1..]
    xs.push(9)
    fmt.println("{part.len}")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:5: ошибка: xs меняется, а part (строка 5) смотрит на неё и используется дальше (строка 7); возьмите копию: part := xs[1..].clone(), или закончите с part раньше
        xs.push(9)
        ^</pre></div>
</div></details>

<details><summary>part[...] нельзя менять: part — вид на часть чужого списка: его только читают <span>— e113_slice_readonly.k</span></summary><div class="inner">
<p>Через вид не меняют: это чужие элементы.</p>
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {1, 2, 3}
    part := &amp;xs[1..]
    part[0] = 5
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:9: ошибка: part[...] нельзя менять: part — вид на часть чужого списка: его только читают
        part[0] = 5
            ^</pre></div>
</div></details>

<details><summary>..T — только последний параметр <span>— e114_variadic_last.k</span></summary><div class="inner">
<p>..T — только последний параметр.</p>
<div class="code"><pre class="k">fun a(xs: ..int, y: int) {}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:7: ошибка: ..T — только последний параметр
    fun a(xs: ..int, y: int) {}
          ^</pre></div>
</div></details>

<details><summary>xs живёт в арене level: отдать его нельзя (он освободится вместе с ней); копия в куче — xs.clone() <span>— e115_arena_move.k</span></summary><div class="inner">
<p>Список из арены не отдают: он освободится вместе с ней.</p>
<div class="code"><pre class="k">fun f() -&gt; list[int] {
    level: arena = {}
    xs: list[int] in level = {}
    xs.push(1)
    return xs
}

fun main() {
    _ = f()
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:12: ошибка: xs живёт в арене level: отдать его нельзя (он освободится вместе с ней); копия в куче — xs.clone()
        return xs
               ^</pre></div>
</div></details>

<details><summary>арену не присвоить: то, что в ней, осталось бы без памяти; освободить всё — a.reset() <span>— e116_arena_assign.k</span></summary><div class="inner">
<p>Арену не присваивают: списки в ней остались бы без памяти.</p>
<div class="code"><pre class="k">fun main() {
    a: arena = {}
    b: arena = {}
    a = b
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:5: ошибка: арену не присвоить: то, что в ней, осталось бы без памяти; освободить всё — a.reset()
        a = b
        ^</pre></div>
</div></details>

<details><summary>арена mem — объявите её выше tiles: она освобождается после того, что в ней <span>— e117_arena_field_order.k</span></summary><div class="inner">
<p>Арена в структуре — выше своих списков: она освобождается после них.</p>
<div class="code"><pre class="k">struct Level {
    tiles: list[int] in mem
    mem: arena
}

fun main() {
    l: Level = {}
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:25: ошибка: арена mem — объявите её выше tiles: она освобождается после того, что в ней
        tiles: list[int] in mem
                            ^</pre></div>
</div></details>

<details><summary>сбрасывает арену её хозяин: a — *-параметр, а в ней могут быть списки того, кто её дал <span>— e118_arena_reset_param.k</span></summary><div class="inner">
<p>Освобождает арену тот, кто её объявил.</p>
<div class="code"><pre class="k">fun clear(a: *arena) {
    a.reset()
}

fun main() {
    a: arena = {}
    clear(*a)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:5: ошибка: сбрасывает арену её хозяин: a — *-параметр, а в ней могут быть списки того, кто её дал
        a.reset()
        ^
пример.k:7:11: ошибка: clear: арена a передана для выделения памяти и одновременно меняется через a; передайте один путь к ней
        clear(*a)
              ^</pre></div>
</div></details>

<details><summary>build.os не бывает "windos": есть linux, android, windows, macos, ios, web <span>— e119_when_typo.k</span></summary><div class="inner">
<p>Опечатка в имени системы была бы «ложью» везде — это ошибка.</p>
<div class="code"><pre class="k">fun main() {
    when build.os == "windos" {
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:19: ошибка: build.os не бывает "windos": есть linux, android, windows, macos, ios, web
        when build.os == "windos" {
                      ^</pre></div>
</div></details>

<details><summary>условие when известно при сборке: build.os, build.arch, строки, true, false и == != &amp;&amp; || ! — when build.os == "android" { ... } <span>— e120_when_not_const.k</span></summary><div class="inner">
<p>Условие when известно при сборке; значения программы — для if.</p>
<div class="code"><pre class="k">fun main() {
    n := 3
    when n &gt; 1 {
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:10: ошибка: условие when известно при сборке: build.os, build.arch, строки, true, false и == != &amp;&amp; || ! — when build.os == "android" { ... }
        when n &gt; 1 {
             ^</pre></div>
</div></details>

<details><summary>partial switch больше нет: part switch x { ... } (не все значения — нарочно) <span>— e121_partial_old.k</span></summary><div class="inner">
<p>partial switch — старая запись: теперь part switch.</p>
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:5: ошибка: partial switch больше нет: part switch x { ... } (не все значения — нарочно)
        partial switch d {
        ^</pre></div>
</div></details>

<details><summary>thread.run больше нет: thread f(x) — процедура и её аргументы после слова thread <span>— e122_thread_run.k</span></summary><div class="inner">
<p>thread.run(f, x) — старая запись; теперь thread f(x), как task f(x)</p>
<div class="code"><pre class="k">import "std:thread"

fun work(n: int) -&gt; int {
    return n * 2
}

fun main() {
    t := thread.run(work, 1)
    t.wait()
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:17: ошибка: thread.run больше нет: thread f(x) — процедура и её аргументы после слова thread
        t := thread.run(work, 1)
                    ^
пример.k:9:11: ошибка: результат t.wait(...) (int) не взят: x := t.wait(...), или _ = t.wait(...) — выбросить нарочно
        t.wait()
              ^</pre></div>
</div></details>

<details><summary>+% — по кругу, для целых, а здесь f64 (у дробных переполнения нет: просто +, -, *) <span>— e123_wrap_float.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := 1.5
    b := a +% 2.0
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:12: ошибка: +% — по кругу, для целых, а здесь f64 (у дробных переполнения нет: просто +, -, *)
        b := a +% 2.0
               ^</pre></div>
</div></details>

<details><summary>нет такой процедуры: min — может, math.min? <span>— e124_no_proc_hint.k</span></summary><div class="inner">
<p>Процедура есть в подключённом пакете — подсказка; ошибка о типе после неё не печатается.</p>
<div class="code"><pre class="k">import "std:math"

fun main() {
    best := 1e9
    best = min(best, 2.0)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:12: ошибка: нет такой процедуры: min — может, math.min?
        best = min(best, 2.0)
               ^</pre></div>
</div></details>

<details><summary>ожидалось выражение, а здесь [: список пишется в { }, с типом — xs: list[int] = {1, 2, 3} <span>— e125_list_brackets.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs := [3, 1, 4]
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:11: ошибка: ожидалось выражение, а здесь [: список пишется в { }, с типом — xs: list[int] = {1, 2, 3}
        xs := [3, 1, 4]
              ^</pre></div>
</div></details>

<details><summary>s.hp нельзя менять: s — shared: его читают все задачи и потоки сразу, менять нельзя (своя копия — .clone(), менять вместе — mutex[T]) <span>— e126_shared_change.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Level {
    hp: int
}

fun main() {
    s := shared[Level](Level{hp: 3})
    s.hp = 5
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:7: ошибка: s.hp нельзя менять: s — shared: его читают все задачи и потоки сразу, менять нельзя (своя копия — .clone(), менять вместе — mutex[T])
        s.hp = 5
          ^</pre></div>
</div></details>

<details><summary>часть значения нельзя забрать: копия — .clone(), или забрать с пустым на месте — .take() <span>— e127_shared_take.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Level {
    tiles: list[int]
}

fun main() {
    s := shared[Level](Level{})
    xs := s.tiles
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:13: ошибка: часть значения нельзя забрать: копия — .clone(), или забрать с пустым на месте — .take()
        xs := s.tiles
                ^</pre></div>
</div></details>

<details><summary>в shared — своё: ptr[int] смотрит на чужую память (сырой указатель ptr[int]) <span>— e128_shared_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    s: shared[ptr[int]] = {}
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:8: ошибка: в shared — своё: ptr[int] смотрит на чужую память (сырой указатель ptr[int])
        s: shared[ptr[int]] = {}
           ^</pre></div>
</div></details>

<details><summary>temp меняется — tick(...) её отпускает (в ней temp.reset()), а b (строка 21) смотрит на неё и используется дальше (строка 23); возьмите копию: b := "{x + 1}".clone(), или закончите с b раньше <span>— e132_temp_reset_call.k</span></summary><div class="inner">
<p>temp.reset() внутри другой процедуры — тоже изменение temp: строка из temp после её вызова смотрела бы в отпущенную память. У задачи (task f(x)) temp своя — ей можно.</p>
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:22:9: ошибка: temp меняется — tick(...) её отпускает (в ней temp.reset()), а b (строка 21) смотрит на неё и используется дальше (строка 23); возьмите копию: b := "{x + 1}".clone(), или закончите с b раньше
        tick()
            ^</pre></div>
</div></details>

<details><summary>on_panic — то, что программа делает при панике (сохранить, записать отчёт), её зовут так: on_panic fun(message: &amp;string), без результата <span>— e133_on_panic_sig.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun on_panic(code: int) {}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:5: ошибка: on_panic — то, что программа делает при панике (сохранить, записать отчёт), её зовут так: on_panic fun(message: &amp;string), без результата
    fun on_panic(code: int) {}
        ^</pre></div>
</div></details>

<details><summary>эта строка только читается (параметр &amp;string, кусок s[a..b]) — .push нельзя; своя копия: m: string = ..., параметр, который меняют: *string <span>— e134_get.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

fun use(s: &amp;string) {
}

fun main() {
    names: list[string] = {"лис", "волк"}
    if n := names.get(0) {
        n.push("ица")
    }
    if n := names.get(1) {
        names.push("ёж")
        use(n)
    }
    part := &amp;names[0..1]
    if p := *part.get(0) {
        p.push("!")
    }
    groups: list[list[int]] = {}
    g := groups.get(0) or {}
    prices: map[string, int] = {}
    if p := *prices.has("щит") {
        p += 5
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:11: ошибка: эта строка только читается (параметр &amp;string, кусок s[a..b]) — .push нельзя; своя копия: m: string = ..., параметр, который меняют: *string
            n.push("ица")
              ^
пример.k:16:22: ошибка: part — вид на часть чужого списка, его только читают: if v := part.get(i)
        if p := *part.get(0) {
                         ^
пример.k:20:20: ошибка: get смотрит на значение, а не копирует, а list[int] владеет памятью: if v := &amp;xs.get(i) { ... } (смотрит), xs.get(i)?.поле, копия — xs[i].clone()
        g := groups.get(0) or {}
                       ^
пример.k:22:24: ошибка: if p := *... — только с get: if p := *xs.get(i), m.get(k) или p.get(h) { ... }
        if p := *prices.has("щит") {
                           ^
пример.k:23:9: ошибка: += — только для чисел, а здесь bool
            p += 5
            ^
пример.k:12:9: ошибка: names меняется, а n (строка 11) смотрит на неё и используется дальше (строка 13); возьмите копию: n := names.get(1).clone(), или закончите с n раньше
            names.push("ёж")
            ^</pre></div>
</div></details>

<details><summary>первым — строка формата в кавычках: "x = {x}" (или одно значение: fmt.println(x)) <span>— e135_println_two.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

import "std:fmt"

fun main() {
    a := 1
    fmt.println(a, a)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:16: ошибка: первым — строка формата в кавычках: "x = {x}" (или одно значение: fmt.println(x))
        fmt.println(a, a)
                   ^</pre></div>
</div></details>

<details><summary>«in» — только в for; есть ли в наборе — held.has(Button.Jump) <span>— e136_set_in.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

enum Button {
    Jump
    Run
}

fun main() {
    held: set[Button] = {}
    ok := Button.Jump in held
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:10:23: ошибка: «in» — только в for; есть ли в наборе — held.has(Button.Jump)
        ok := Button.Jump in held
                          ^</pre></div>
</div></details>

<details><summary>xs меняется, пока по xs идёт цикл (строка 3): добавить, убрать или заменить во время обхода нельзя — то, что цикл сейчас читает, переехало бы или освободилось; соберите изменения и примените после цикла <span>— e137_remove_in_loop.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:17: ошибка: xs меняется, пока по xs идёт цикл (строка 3): добавить, убрать или заменить во время обхода нельзя — то, что цикл сейчас читает, переехало бы или освободилось; соберите изменения и примените после цикла
                _ = xs.remove(0)
                    ^
пример.k:9:25: ошибка: part — вид на часть чужого списка, его только читают; свой — part.clone()
        _ = part.swap_remove(0)
                            ^</pre></div>
</div></details>

<details><summary>? у T?: has возвращает bool — что вернуть, когда ничего нет, скажите: or return false <span>— e138_or_return_bool.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:21: ошибка: ? у T?: has возвращает bool — что вернуть, когда ничего нет, скажите: or return false
        i := find(xs, 3)?
                        ^
пример.k:20:18: ошибка: ? передаёт ошибку string: процедура должна возвращать T or string
        n := parse(s)?
                     ^</pre></div>
</div></details>

<details><summary>нет такого имени: gold <span>— e139_text_unknown_name.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"
import "std:temp"

fun main() {
    hp := 5
    a := &amp;"hp {hp}, золото {gold}"     // hp есть — значит, подстановка; gold нет
    b := &amp;"волков: {hp}"
    temp.reset()
    fmt.println(b)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:29: ошибка: нет такого имени: gold
        a := &amp;"hp {hp}, золото {gold}"     // hp есть — значит, подстановка; gold нет
                                ^
пример.k:8:15: ошибка: temp меняется, а b (строка 7) смотрит на неё и используется дальше (строка 9); возьмите копию: b := "волков: {hp}".clone(), или закончите с b раньше
        temp.reset()
                  ^</pre></div>
</div></details>

<details><summary>у строки нет lines; её процедуры — в std:strings (import "std:strings", тогда s.lines(), s.split(","), s.trim() ...) <span>— e140_str_method_no_import.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    for l in &amp;"а\nб".lines() {
        fmt.println(l)
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:22: ошибка: у строки нет lines; её процедуры — в std:strings (import "std:strings", тогда s.lines(), s.split(","), s.trim() ...)
        for l in &amp;"а\nб".lines() {
                         ^
пример.k:4:27: ошибка: обходить можно список, массив, map, pool, set, строку, диапазон a..b, перечисление или вызов, дающий T? (for x in it.next() — каждый круг, до none); здесь int
        for l in &amp;"а\nб".lines() {
                              ^</pre></div>
</div></details>

<details><summary>@align(N): N — степень двойки до 4096 (1, 2, 4 ... 64 ...), а здесь 48 <span>— e141_align_not_pow2.k</span></summary><div class="inner">
<p>@align(N): N — степень двойки</p>
<div class="code"><pre class="k">struct S {
    @align(48) x: int
}

fun main() {
    s: S = {}
    _ = s
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:12: ошибка: @align(N): N — степень двойки до 4096 (1, 2, 4 ... 64 ...), а здесь 48
        @align(48) x: int
               ^</pre></div>
</div></details>

<details><summary>ps[...] — элемент soa list: его поля в разных массивах, одного места у него нет; меняйте поля (ps[...].x = ...) или передайте список и номер <span>— e142_soa_place.k</span></summary><div class="inner">
<p>у элемента soa list нет одного места в памяти: &amp;ps[i] — нельзя, поля — можно</p>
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:13:12: ошибка: ps[...] — элемент soa list: его поля в разных массивах, одного места у него нет; меняйте поля (ps[...].x = ...) или передайте список и номер
        hit(*ps[0])
               ^</pre></div>
</div></details>

<details><summary>soa list[Named]: поля структуры — без своей памяти (числа, bool, vec, перечисления, массивы); у Named есть строка или список — обычный list[Named] <span>— e143_soa_owning.k</span></summary><div class="inner">
<p>soa list[T]: T — структура, поля которой не владеют памятью</p>
<div class="code"><pre class="k">struct Named {
    name: string
    hp: int
}

fun main() {
    xs: soa list[Named] = {}
    _ = xs.len
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:9: ошибка: soa list[Named]: поля структуры — без своей памяти (числа, bool, vec, перечисления, массивы); у Named есть строка или список — обычный list[Named]
        xs: soa list[Named] = {}
            ^</pre></div>
</div></details>

<details><summary>proc теперь пишется fun: fun имя(...) { } (kontur fmt заменит сам) <span>— e144_proc_is_fun.k</span></summary><div class="inner">
<div class="code"><pre class="k">proc add(a: int, b: int) -&gt; int { return a + b }</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:1: ошибка: proc теперь пишется fun: fun имя(...) { } (kontur fmt заменит сам)
    proc add(a: int, b: int) -&gt; int { return a + b }
    ^</pre></div>
</div></details>

<details><summary>pub — перед объявлением: pub fun name(...), pub struct Name {...}, pub x: int <span>— e145_pub_place.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Rect {
    w pub: f64
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:7: ошибка: pub — перед объявлением: pub fun name(...), pub struct Name {...}, pub x: int
        w pub: f64
          ^
пример.k:2:10: ошибка: после модификатора видимости — fun, struct, enum, union, const или имя переменной/поля
        w pub: f64
             ^</pre></div>
</div></details>

<details><summary>в Dir нет значения 5: их 2, от 0 до 1 <span>— e146_enum_const_out_of_range.k</span></summary><div class="inner">
<div class="code"><pre class="k">enum Dir {
    Up
    Down
}

fun main() {
    d := Dir(5)
    _ = d
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:14: ошибка: в Dir нет значения 5: их 2, от 0 до 1
        d := Dir(5)
                 ^</pre></div>
</div></details>

<details><summary>defer читает xs, а он забран раньше (строка 10): defer сработает в конце блока и увидел бы пустое; забирайте копию — xs.clone(), или после defer не забирайте <span>— e147_defer_moved.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:5: ошибка: defer читает xs, а он забран раньше (строка 10): defer сработает в конце блока и увидел бы пустое; забирайте копию — xs.clone(), или после defer не забирайте
        defer fmt.println("{xs.len}")
        ^</pre></div>
</div></details>

<details><summary>for с тремя частями (i := 0; i &lt; n; i++) в Kontur нет: for i in 0..n — от 0 до n-1 (a..=b — с концом, по списку — for x in xs, с номером — for i, x in xs) <span>— e148_c_for.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    t := 0
    for i := 0;
    i &lt; 10;
    i += 2 {
        t += i
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:9: ошибка: for с тремя частями (i := 0; i &lt; n; i++) в Kontur нет: for i in 0..n — от 0 до n-1 (a..=b — с концом, по списку — for x in xs, с номером — for i, x in xs)
        for i := 0;
            ^</pre></div>
</div></details>

<details><summary>в условии if сравнивают через ==, а = — присваивание: if x == 5 { } <span>— e149_if_assign.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    x := 1
    if x = 5 {
        x += 1
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:10: ошибка: в условии if сравнивают через ==, а = — присваивание: if x == 5 { }
        if x = 5 {
             ^</pre></div>
</div></details>

<details><summary>errdefer — для выхода с ошибкой из T or E, а count такой результат не возвращает; всегда — defer <span>— e150_errdefer_no_err.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun count() -&gt; int {
    errdefer count_failed()
    return 1
}

fun count_failed() {
}

fun main() {
    _ = count()
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:5: ошибка: errdefer — для выхода с ошибкой из T or E, а count такой результат не возвращает; всегда — defer
        errdefer count_failed()
        ^</pre></div>
</div></details>

<details><summary>Lock не скопировать: у Lock свой @drop (release) — отпускают один раз; передайте сам (он перейдёт) или по &amp; <span>— e151_drop_clone.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:17: ошибка: Lock не скопировать: у Lock свой @drop (release) — отпускают один раз; передайте сам (он перейдёт) или по &amp;
        b := a.clone()
                    ^</pre></div>
</div></details>

<details><summary>@drop release: один параметр — *Lock (поменять и отпустить) или Lock (забрать) <span>— e152_drop_param.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Lock {
    id: int
}

@drop
fun release(l: &amp;Lock) {
}

fun main() {
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:5: ошибка: @drop release: один параметр — *Lock (поменять и отпустить) или Lock (забрать)
    fun release(l: &amp;Lock) {
        ^</pre></div>
</div></details>

<details><summary>результат twice(...) (int) не взят: x := twice(...), или _ = twice(...) — выбросить нарочно <span>— e153_result_dropped.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun twice(x: int) -&gt; int {
    return x * 2
}

fun main() {
    twice(3)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:10: ошибка: результат twice(...) (int) не взят: x := twice(...), или _ = twice(...) — выбросить нарочно
        twice(3)
             ^</pre></div>
</div></details>

<details><summary>?. — после T? (значение или ничего), а здесь Hero: просто h.name <span>— e154_opt_field_not_option.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Hero {
    name: string
}

fun main() {
    h := Hero{name: "Илья"}
    n := h?.name
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:13: ошибка: ?. — после T? (значение или ничего), а здесь Hero: просто h.name
        n := h?.name
                ^</pre></div>
</div></details>

<details><summary>{4} — одно число, подставлять нечего: скобки как текст — {{4}}, регулярное выражение — r"…" (\d{4} в нём — как написано) <span>— e155_interp_number.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:regex"

fun main() {
    date := regex.compile("\\d{4}-\\d{2}")?
    _ = date
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:31: ошибка: {4} — одно число, подставлять нечего: скобки как текст — {{4}}, регулярное выражение — r"…" (\d{4} в нём — как написано)
        date := regex.compile("\\d{4}-\\d{2}")?
                                  ^
пример.k:4:37: ошибка: {2} — одно число, подставлять нечего: скобки как текст — {{2}}, регулярное выражение — r"…" (\d{4} в нём — как написано)
        date := regex.compile("\\d{4}-\\d{2}")?
                                        ^
пример.k:4:43: ошибка: ? передаёт ошибку string: процедура должна возвращать T or string
        date := regex.compile("\\d{4}-\\d{2}")?
                                              ^</pre></div>
</div></details>

<details><summary>text меняется, а l (строка 5) смотрит в неё — каждый круг цикла: то, на что он смотрит, могло бы освободиться или переехать; меняйте после цикла (или возьмите копию: l.clone()) <span>— e156_iter_text_changed.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:strings"

fun main() {
    text := "a\nb".clone()
    for l in &amp;strings.each_line(&amp;text) {
        text.push(l)
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:9: ошибка: text меняется, а l (строка 5) смотрит в неё — каждый круг цикла: то, на что он смотрит, могло бы освободиться или переехать; меняйте после цикла (или возьмите копию: l.clone())
            text.push(l)
            ^
пример.k:6:19: ошибка: push меняет text, а этот аргумент смотрит на text — то же значение (его могут освободить, пока его читают); передайте копию: .clone()
            text.push(l)
                      ^
пример.k:6:9: ошибка: text меняется, а l (строка 5) смотрит на неё и используется дальше (строка 6); возьмите копию: l := strings.each_line(&amp;text).clone(), или закончите с l раньше
            text.push(l)
            ^</pre></div>
</div></details>

<details><summary>first живёт дольше, чем text, на которую он смотрит (она освободится раньше); своя копия — (strings.each_line(&amp;text, *it) or "").clone() <span>— e157_iter_outlives.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:47: ошибка: first живёт дольше, чем text, на которую он смотрит (она освободится раньше); своя копия — (strings.each_line(&amp;text, *it) or "").clone()
            first = strings.each_line(&amp;text, *it) or ""
                                                  ^</pre></div>
</div></details>

<details><summary>total: T = Point, а у Point нет area — ни поля, ни процедуры area(x: Point) (нужно: [T: has area]) <span>— e158_has_missing.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:14: ошибка: total: T = Point, а у Point нет area — ни поля, ни процедуры area(x: Point) (нужно: [T: has area])
        _ = total(ps)
                 ^</pre></div>
</div></details>

<details><summary>via меняет длину xs (grow (push), пример.k:6), а это часть чужого списка: её длина — не своя; дайте весь список или копию — .clone() <span>— e159_slice_resized.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:11:14: ошибка: via меняет длину xs (grow (push), пример.k:6), а это часть чужого списка: её длина — не своя; дайте весь список или копию — .clone()
        via(*nums[1..])
                 ^</pre></div>
</div></details>

<details><summary>v нельзя менять: v — вид на часть чужого списка: его только читают <span>— e160_slice_view_var.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:sort"

fun main() {
    nums: list[int] = {3, 2, 1}
    v := &amp;nums[0..2]
    sort.asc(*v)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:15: ошибка: v нельзя менять: v — вид на часть чужого списка: его только читают
        sort.asc(*v)
                  ^
пример.k:6:15: ошибка: v — вид на часть чужого списка, через него только читают; менять часть — прямо в вызове: asc(&amp;xs[a..b])
        sort.asc(*v)
                  ^</pre></div>
</div></details>

<details><summary>Count — итератор: обход вызовом, он делается каждый круг — for x in c.next() <span>— e161_iter_no_call.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:15: ошибка: Count — итератор: обход вызовом, он делается каждый круг — for x in c.next()
        for x in &amp;c {
                  ^</pre></div>
</div></details>

<details><summary>text меняется, а b (строка 7) смотрит на неё и используется дальше (строка 9); возьмите копию: b := inner(&amp;text).clone(), или закончите с b раньше <span>— e163_view_result_changed.k</span></summary><div class="inner">
<p>Своя процедура, которая возвращает кусок параметра, отдаёт вид — как strings.trim.</p>
<div class="code"><pre class="k">fun inner(s: &amp;string) -&gt; &amp;string {
    return s[1..s.len - 1]
}

fun main() {
    text := "[ёж]".clone()
    b := &amp;inner(&amp;text)
    text.push("!")
    _ = b.len
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:5: ошибка: text меняется, а b (строка 7) смотрит на неё и используется дальше (строка 9); возьмите копию: b := inner(&amp;text).clone(), или закончите с b раньше
        text.push("!")
        ^</pre></div>
</div></details>

<details><summary>last живёт дольше, чем t, на которую он смотрит (она освободится раньше); своя копия — t[0..4].clone() <span>— e164_view_var_outlives.k</span></summary><div class="inner">
<p>Вид в переменную — без копии; если хозяин умирает раньше — ошибка с .clone().</p>
<div class="code"><pre class="k">fun main() {
    last: &amp;string = {}
    for i in 0..3 {
        t := "круг {i}".clone()
        last = t[0..4]
    }
    _ = last.len
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:17: ошибка: last живёт дольше, чем t, на которую он смотрит (она освободится раньше); своя копия — t[0..4].clone()
            last = t[0..4]
                    ^</pre></div>
</div></details>

<details><summary>-&gt; &amp;T задаёт заимствованный результат функции, а структура хранит своё. Итератору — только где он сейчас (at: int), а строку — параметром: fun next(it: *Token, s: &amp;string) -&gt; string?, for x in next(*it, &amp;text) <span>— e167_no_view_attr.k</span></summary><div class="inner">
<p>@view больше нет: структура хранит своё; итератору — номер, строку — параметром.</p>
<div class="code"><pre class="k">@view
struct Token {
    text: string
}

fun main() {
    t: Token = {}
    _ = t.text.len
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:2: ошибка: -&gt; &amp;T задаёт заимствованный результат функции, а структура хранит своё. Итератору — только где он сейчас (at: int), а строку — параметром: fun next(it: *Token, s: &amp;string) -&gt; string?, for x in next(*it, &amp;text)
    @view
     ^</pre></div>
</div></details>

<details><summary>нужен свой list[int], а это вид на часть чужого; для чтения — name := &amp;..., независимая копия — .clone() <span>— e168_view_field.k</span></summary><div class="inner">
<p>В поле — своё: вид (часть чужого списка) туда не положить.</p>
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:11:25: ошибка: нужен свой list[int], а это вид на часть чужого; для чтения — name := &amp;..., независимая копия — .clone()
        b := Bad{part: first(&amp;xs)}
                            ^</pre></div>
</div></details>

<details><summary>swap_parts: xs[0..3] и xs[2..5] могут задеть один элемент, а меняются обе; две части одного списка в одном вызове — только те, что не пересекаются: границы-числа (xs[0..2], xs[2..4]) или конец одной — начало другой (xs[..i], xs[i..]) <span>— e169_two_parts_overlap.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun swap_parts(a: *list[int], b: *list[int]) {
}

fun main() {
    xs: list[int] = {1, 2, 3, 4, 5, 6}
    swap_parts(*xs[0..3], *xs[2..5])
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:15: ошибка: swap_parts: xs[0..3] и xs[2..5] могут задеть один элемент, а меняются обе; две части одного списка в одном вызове — только те, что не пересекаются: границы-числа (xs[0..2], xs[2..4]) или конец одной — начало другой (xs[..i], xs[i..])
        swap_parts(*xs[0..3], *xs[2..5])
                  ^</pre></div>
</div></details>

<details><summary>nums меняется, а m (строка 7) смотрит на неё и используется дальше (строка 9); возьмите копию: m := middle(&amp;nums).clone(), или закончите с m раньше <span>— e172_view_list_result_changed.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun middle(xs: &amp;list[int]) -&gt; &amp;list[int] {
    return xs[1..xs.len - 1]
}

fun main() {
    nums: list[int] = {1, 2, 3, 4}
    m := &amp;middle(&amp;nums)
    nums.push(5)
    _ = m.len
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:5: ошибка: nums меняется, а m (строка 7) смотрит на неё и используется дальше (строка 9); возьмите копию: m := middle(&amp;nums).clone(), или закончите с m раньше
        nums.push(5)
        ^</pre></div>
</div></details>

<details><summary>set[Format] нельзя: у Format числа заданы (= N), а set — бит на значение по порядку; флаги из чисел — u32 со своими битами и &amp; | <span>— e173_enum_values_set.k</span></summary><div class="inner">
<div class="code"><pre class="k">enum Format u32 {
    RGBA8 = 37
}

fun main() {
    s: set[Format] = {}
    x := Format(5)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:8: ошибка: set[Format] нельзя: у Format числа заданы (= N), а set — бит на значение по порядку; флаги из чисел — u32 со своими битами и &amp; |
        s: set[Format] = {}
           ^
пример.k:7:17: ошибка: в Format нет значения с числом 5
        x := Format(5)
                    ^</pre></div>
</div></details>

<details><summary>нужен MeshId, а здесь TexId <span>— e174_distinct_handles.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:19:10: ошибка: нужен MeshId, а здесь TexId
        draw(t, m)
             ^
пример.k:19:13: ошибка: нужен TexId, а здесь MeshId
        draw(t, m)
                ^
пример.k:21:15: ошибка: нужен vec4, а здесь Color
        v: vec4 = c
                  ^</pre></div>
</div></details>

<details><summary>f16 только хранят: h = f16(f32(h) + x) <span>— e175_f16_math.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    h := f16(1)
    h += f32(2)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:5: ошибка: f16 только хранят: h = f16(f32(h) + x)
        h += f32(2)
        ^</pre></div>
</div></details>

<details><summary>cur.s меняется, а w (строка 12) смотрит на неё и используется дальше (строка 14); возьмите копию: w := word(*cur).clone(), или закончите с w раньше <span>— e176_view_field_changed.k</span></summary><div class="inner">
<p>Вид на c.s: пока он нужен, c.s не меняется (а c.at — можно).</p>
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:13:9: ошибка: cur.s меняется, а w (строка 12) смотрит на неё и используется дальше (строка 14); возьмите копию: w := word(*cur).clone(), или закончите с w раньше
        cur.s.push("!")
            ^</pre></div>
</div></details>

<details><summary>нужен i32, а здесь int <span>— e176_widen_narrow.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: int = 5
    b: i32 = a
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:14: ошибка: нужен i32, а здесь int
        b: i32 = a
                 ^</pre></div>
</div></details>

<details><summary>a меняется, а b (строка 4) смотрит на неё и используется дальше (строка 6); возьмите копию: b := a.clone(), или закончите с b раньше <span>— e177_view_var_changed.k</span></summary><div class="inner">
<p>b := a — вид: пока b нужен, a не меняется.</p>
<div class="code"><pre class="k">fun main() {
    a: list[int] = {}
    a.push(1)
    b := &amp;a
    a.push(2)
    _ = b.len
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:5: ошибка: a меняется, а b (строка 4) смотрит на неё и используется дальше (строка 6); возьмите копию: b := a.clone(), или закончите с b раньше
        a.push(2)
        ^</pre></div>
</div></details>

<details><summary>нужен int, а здесь u64 <span>— e177_widen_sign.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: u64 = 5
    b: int = a
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:14: ошибка: нужен int, а здесь u64
        b: int = a
                 ^</pre></div>
</div></details>

<details><summary>нужен f32, а здесь f64 <span>— e178_widen_float.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: f64 = 5
    b: f32 = a
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:14: ошибка: нужен f32, а здесь f64
        b: f32 = a
                 ^</pre></div>
</div></details>

<details><summary>for по m.get("a"): get ничего не меняет — каждый круг то же значение, цикл не кончился бы; одно значение — if v := m.get("a") { ... } <span>— e179_for_get.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[string, int] = {}
    m["a"] = 1
    for v in &amp;m.get("a") {
        _ = v
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:20: ошибка: for по m.get("a"): get ничего не меняет — каждый круг то же значение, цикл не кончился бы; одно значение — if v := m.get("a") { ... }
        for v in &amp;m.get("a") {
                       ^</pre></div>
</div></details>

<details><summary>v.values[...] нельзя менять: v — элемент цикла (for v in *... — чтобы менять) <span>— e179_large_readonly.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:17: ошибка: v.values[...] нельзя менять: v — элемент цикла (for v in *... — чтобы менять)
            v.values[0] = 1
                    ^</pre></div>
</div></details>

<details><summary>m меняется, пока xs смотрит в него (строка 4): добавление или удаление могли бы переложить элементы, и xs смотрел бы на чужое; меняйте после if <span>— e180_map_insert_borrow.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, list[int]] = {}
    m[1].push(1)
    if xs := &amp;m.get(1) {
        m[2].push(2)
        assert(xs.len == 1)
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:10: ошибка: m меняется, пока xs смотрит в него (строка 4): добавление или удаление могли бы переложить элементы, и xs смотрел бы на чужое; меняйте после if
            m[2].push(2)
             ^</pre></div>
</div></details>

<details><summary>xs меняется, пока по xs идёт цикл (строка 8): добавить, убрать или заменить во время обхода нельзя — то, что цикл сейчас читает, переехало бы или освободилось; соберите изменения и примените после цикла <span>— e181_large_for_resize.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:9: ошибка: xs меняется, пока по xs идёт цикл (строка 8): добавить, убрать или заменить во время обхода нельзя — то, что цикл сейчас читает, переехало бы или освободилось; соберите изменения и примените после цикла
            xs.push(Big{})
            ^</pre></div>
</div></details>

<details><summary>e уже забран в spawn(...) (строка 17): там e: Enemy; если e ещё нужен — передайте e.clone() <span>— e181_own_moved.k</span></summary><div class="inner">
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
    e := Enemy{name: "волк"}
    spawn(*w, e)
    e.path.push({1, 1})
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:18:5: ошибка: e уже забран в spawn(...) (строка 17): там e: Enemy; если e ещё нужен — передайте e.clone()
        e.path.push({1, 1})
        ^</pre></div>
</div></details>

<details><summary>не хватает аргумента it для each_line: это место итератора — в for его заводит сам цикл (for x in each_line(...)), а здесь оно своё: it: strings.Lines, потом each_line(..., &amp;it) <span>— e182_iter_outside_for.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:strings"

fun main() {
    text := "a\nb"
    l := strings.each_line(text)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:27: ошибка: не хватает аргумента it для each_line: это место итератора — в for его заводит сам цикл (for x in each_line(...)), а здесь оно своё: it: strings.Lines, потом each_line(..., &amp;it)
        l := strings.each_line(text)
                              ^</pre></div>
</div></details>

<details><summary>temp меняется — relay(...) её отпускает (в ней temp.reset()), а t (строка 14) смотрит на неё и используется дальше (строка 21); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше <span>— e182_temp_callback.k</span></summary><div class="inner">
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
    t := &amp;"раз {one}"
    f := fun() {
        temp.reset()
    }
    relay(f)
    two := 2
    u := &amp;"два {two}"
    fmt.println("{t} {u}")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:18:10: ошибка: temp меняется — relay(...) её отпускает (в ней temp.reset()), а t (строка 14) смотрит на неё и используется дальше (строка 21); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше
        relay(f)
             ^</pre></div>
</div></details>

<details><summary>x[a, b] — так пишут только тип из нескольких: Pair[int, string]{...}; номер — один: xs[i] <span>— e183_index_comma.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {1, 2}
    _ = xs[0, 1]
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:15: ошибка: x[a, b] — так пишут только тип из нескольких: Pair[int, string]{...}; номер — один: xs[i]
        _ = xs[0, 1]
                  ^</pre></div>
</div></details>

<details><summary>temp меняется — f(...) её отпускает (в ней temp.reset()), а t (строка 6) смотрит на неё и используется дальше (строка 13); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше <span>— e183_temp_value.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:temp"
import "std:fmt"

fun main() {
    one := 1
    t := &amp;"раз {one}"
    f := fun() {
        temp.reset()
    }
    f()
    two := 2
    u := &amp;"два {two}"
    fmt.println("{t} {u}")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:10:6: ошибка: temp меняется — f(...) её отпускает (в ней temp.reset()), а t (строка 6) смотрит на неё и используется дальше (строка 13); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше
        f()
         ^</pre></div>
</div></details>

<details><summary>names меняется, а t (строка 15) смотрит на неё и используется дальше (строка 17); возьмите копию: t := names[0].clone(), или закончите с t раньше <span>— e184_global_effect.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

names: list[string] = {}

fun mutate() {
    names.clear()
}

fun indirect(f: fun()) {
    f()
}

fun main() {
    names.push("один")
    t := &amp;names[0]
    indirect(mutate)
    fmt.println(t)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:16:13: ошибка: names меняется, а t (строка 15) смотрит на неё и используется дальше (строка 17); возьмите копию: t := names[0].clone(), или закончите с t раньше
        indirect(mutate)
                ^</pre></div>
</div></details>

<details><summary>temp меняется — f(...) её отпускает (в ней temp.reset()), а t (строка 14) смотрит на неё и используется дальше (строка 17); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше <span>— e185_temp_returned.k</span></summary><div class="inner">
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
    t := &amp;"раз {one}"
    f := make()
    f()
    fmt.println(t)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:16:6: ошибка: temp меняется — f(...) её отпускает (в ней temp.reset()), а t (строка 14) смотрит на неё и используется дальше (строка 17); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше
        f()
         ^</pre></div>
</div></details>

<details><summary>temp меняется — a.run(...) её отпускает (в ней temp.reset()), а t (строка 10) смотрит на неё и используется дальше (строка 15); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше <span>— e186_temp_field.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:temp"
import "std:fmt"

struct Action {
    run: fun()
}

fun main() {
    one := 1
    t := &amp;"раз {one}"
    a := Action{run: fun() {
        temp.reset()
    }}
    a.run()
    fmt.println(t)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:14:10: ошибка: temp меняется — a.run(...) её отпускает (в ней temp.reset()), а t (строка 10) смотрит на неё и используется дальше (строка 15); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше
        a.run()
             ^</pre></div>
</div></details>

<details><summary>names меняется, пока по names идёт цикл (строка 9): добавить, убрать или заменить во время обхода нельзя — то, что цикл сейчас читает, переехало бы или освободилось; соберите изменения и примените после цикла <span>— e187_global_iteration.k</span></summary><div class="inner">
<div class="code"><pre class="k">names: list[string] = {}

fun mutate() {
    names.clear()
}

fun main() {
    names.push("один")
    for name in &amp;names {
        mutate()
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:10:15: ошибка: names меняется, пока по names идёт цикл (строка 9): добавить, убрать или заменить во время обхода нельзя — то, что цикл сейчас читает, переехало бы или освободилось; соберите изменения и примените после цикла
            mutate()
                  ^</pre></div>
</div></details>

<details><summary>temp меняется — reset_value(...) её отпускает (в ней temp.reset()), а t (строка 11) смотрит на неё и используется дальше (строка 13); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше <span>— e188_effect_after_widen.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:temp"
import "std:fmt"

fun reset_value() -&gt; i32 {
    temp.reset();
    return 0
}

fun main() {
    one := 1
    t := &amp;"раз {one}"
    result := reset_value() + one
    fmt.println("{t} {result}")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:26: ошибка: temp меняется — reset_value(...) её отпускает (в ней temp.reset()), а t (строка 11) смотрит на неё и используется дальше (строка 13); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше
        result := reset_value() + one
                             ^</pre></div>
</div></details>

<details><summary>temp меняется — a.run(...) её отпускает (в ней temp.reset()), а t (строка 10) смотрит на неё и используется дальше (строка 16); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше <span>— e189_callback_field_assign.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:temp"
import "std:fmt"

struct Action {
    run: fun()
}

fun main() {
    one := 1
    t := &amp;"раз {one}"
    a := Action{run: fun() {}}
    a.run = fun() {
        temp.reset()
    }
    a.run()
    fmt.println(t)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:10: ошибка: temp меняется — a.run(...) её отпускает (в ней temp.reset()), а t (строка 10) смотрит на неё и используется дальше (строка 16); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше
        a.run()
             ^</pre></div>
</div></details>

<details><summary>temp меняется — xs[...](...) её отпускает (в ней temp.reset()), а t (строка 10) смотрит на неё и используется дальше (строка 16); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше <span>— e190_callback_list_push.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:temp"
import "std:fmt"

struct Action {
    run: fun()
}

fun main() {
    one := 1
    t := &amp;"раз {one}"
    xs: list[fun()] = {fun() {}}
    xs.push(fun() {
        temp.reset()
    })
    xs[1]()
    fmt.println(t)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:10: ошибка: temp меняется — xs[...](...) её отпускает (в ней temp.reset()), а t (строка 10) смотрит на неё и используется дальше (строка 16); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше
        xs[1]()
             ^</pre></div>
</div></details>

<details><summary>temp меняется — a.run(...) её отпускает (в ней temp.reset()), а t (строка 16) смотрит на неё и используется дальше (строка 20); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше <span>— e191_callback_mut_parameter.k</span></summary><div class="inner">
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
    t := &amp;"раз {one}"
    a := Action{run: fun() {}}
    replace(*a)
    a.run()
    fmt.println(t)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:19:10: ошибка: temp меняется — a.run(...) её отпускает (в ней temp.reset()), а t (строка 16) смотрит на неё и используется дальше (строка 20); возьмите копию: t := "раз {one}".clone(), или закончите с t раньше
        a.run()
             ^</pre></div>
</div></details>

<details><summary>take(replacement) забирает всю map и оставляет другую map; вынуть значение и удалить ключ — m.remove(k), результат V? <span>— e192_map_take_key.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, int] = {}
    _ = m.take(1)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:15: ошибка: take(replacement) забирает всю map и оставляет другую map; вынуть значение и удалить ключ — m.remove(k), результат V?
        _ = m.take(1)
                  ^</pre></div>
</div></details>

<details><summary>take(replacement) забирает весь pool и оставляет другой pool; вынуть элемент по ручке — p.remove(h), результат T? <span>— e193_pool_take_handle.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    p: pool[int] = {}
    h := p.add(1)
    _ = p.take(h)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:15: ошибка: take(replacement) забирает весь pool и оставляет другой pool; вынуть элемент по ручке — p.remove(h), результат T?
        _ = p.take(h)
                  ^</pre></div>
</div></details>

<details><summary>m меняется, а view (строка 4) смотрит на неё и используется дальше (строка 6); возьмите копию: view := m[1].clone(), или закончите с view раньше <span>— e194_map_remove_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, list[int]] = {}
    m[1].push(7)
    view := &amp;m[1]
    mine := m.remove(1)
    assert(view[0] == 7)
    _ = mine
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:13: ошибка: m меняется, а view (строка 4) смотрит на неё и используется дальше (строка 6); возьмите копию: view := m[1].clone(), или закончите с view раньше
        mine := m.remove(1)
                ^</pre></div>
</div></details>

<details><summary>результат remove(...) (int) не взят: x := remove(...), или _ = remove(...) — выбросить нарочно <span>— e195_remove_custom_result.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:11:11: ошибка: результат remove(...) (int) не взят: x := remove(...), или _ = remove(...) — выбросить нарочно
        remove(*t)
              ^</pre></div>
</div></details>

<details><summary>нужен bool, а здесь bool? <span>— e196_remove_bool.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, bool] = {}
    m[1] = false
    removed: bool = m.remove(1)
    _ = removed
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:29: ошибка: нужен bool, а здесь bool?
        removed: bool = m.remove(1)
                                ^</pre></div>
</div></details>

<details><summary>перед типом результата нужна -&gt;: fun name(...) -&gt; T <span>— e214_missing_arrow.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun value() int {
    return 1
}

fun main() {
    _ = value()
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:13: ошибка: перед типом результата нужна -&gt;: fun name(...) -&gt; T
    fun value() int {
                ^</pre></div>
</div></details>

<details><summary>объявление начинается с ключевого слова: fun value ... <span>— e215_old_declaration.k</span></summary><div class="inner">
<div class="code"><pre class="k">value fun() -&gt; int {
    return 1
}

fun main() {
    _ = value()
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:1: ошибка: объявление начинается с ключевого слова: fun value ...
    value fun() -&gt; int {
    ^</pre></div>
</div></details>

<details><summary>pub допустим у объявления пакета или поля структуры <span>— e216_pub_local.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun invalid(pub a, b: int) {}

fun main() {
    pub a, b: int = {}, {}
    pub c := 0
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:20: ошибка: pub допустим у объявления пакета или поля структуры
    fun invalid(pub a, b: int) {}
                       ^
пример.k:4:12: ошибка: локальное объявление не бывает pub
        pub a, b: int = {}, {}
               ^
пример.k:5:9: ошибка: локальное объявление не бывает pub
        pub c := 0
            ^</pre></div>
</div></details>

<details><summary>m меняется, а values (строка 4) смотрит на неё и используется дальше (строка 6); возьмите копию: values := m[0].clone(), или закончите с values раньше <span>— e217_map_reserve_borrow.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, list[int]] = {}
    m[0].push(1)
    values := &amp;m[0]
    m.reserve(100)
    assert(values[0] == 1)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:5: ошибка: m меняется, а values (строка 4) смотрит на неё и используется дальше (строка 6); возьмите копию: values := m[0].clone(), или закончите с values раньше
        m.reserve(100)
        ^</pre></div>
</div></details>

<details><summary>frame меняется, а title (строка 4) смотрит на неё и используется дальше (строка 6); возьмите копию: title := "FPS: {fps}".clone(), или закончите с title раньше <span>— e249_arena_string_reset.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    frame: arena = {}
    fps := 120
    title: string in frame = "FPS: {fps}"
    frame.reset()
    assert(title.len &gt; 0)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:5: ошибка: frame меняется, а title (строка 4) смотрит на неё и используется дальше (строка 6); возьмите копию: title := "FPS: {fps}".clone(), или закончите с title раньше
        frame.reset()
        ^</pre></div>
</div></details>

<details><summary>frame меняется, а part (строка 4) смотрит на неё и используется дальше (строка 6); возьмите копию: part := text[0..5].clone(), или закончите с part раньше <span>— e250_arena_string_slice_reset.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    frame: arena = {}
    text: string in frame = "hello world"
    part := &amp;text[0..5]
    frame.reset()
    assert(part == "hello")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:5: ошибка: frame меняется, а part (строка 4) смотрит на неё и используется дальше (строка 6); возьмите копию: part := text[0..5].clone(), или закончите с part раньше
        frame.reset()
        ^</pre></div>
</div></details>

<details><summary>outside живёт дольше, чем frame, на которую он смотрит (она освободится раньше); своя копия — text.clone() <span>— e251_arena_string_escape.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    outside: &amp;string = {}
    {
        frame: arena = {}
        text: string in frame = "local"
        outside = text
    }
    assert(outside == "local")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:19: ошибка: outside живёт дольше, чем frame, на которую он смотрит (она освободится раньше); своя копия — text.clone()
            outside = text
                      ^</pre></div>
</div></details>

<details><summary>у арены — .reset(), .reserve(bytes), .used(), .reserved(), .peak(), .growths() <span>— e252_arena_free_removed.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    frame: arena = {}
    frame.free()
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:15: ошибка: у арены — .reset(), .reserve(bytes), .used(), .reserved(), .peak(), .growths()
        frame.free()
                  ^</pre></div>
</div></details>

<details><summary>frame меняется, а title (строка 3) смотрит на неё и используется дальше (строка 6); возьмите копию: title := "local".clone(), или закончите с title раньше <span>— e254_arena_string_defer.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    frame: arena = {}
    title: string in frame = "local"
    defer assert(title.len == 5)
    frame.reset()
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:5: ошибка: frame меняется, а title (строка 3) смотрит на неё и используется дальше (строка 6); возьмите копию: title := "local".clone(), или закончите с title раньше
        frame.reset()
        ^</pre></div>
</div></details>

<details><summary>frame меняется, а title (строка 3) смотрит на неё и используется дальше (строка 7); возьмите копию: title := {}.clone(), или закончите с title раньше <span>— e255_arena_string_empty_reset.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    frame: arena = {}
    title: string in frame = {}
    n := 7
    title = "item {n}"
    frame.reset()
    assert(title.len &gt; 0)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:5: ошибка: frame меняется, а title (строка 3) смотрит на неё и используется дальше (строка 7); возьмите копию: title := {}.clone(), или закончите с title раньше
        frame.reset()
        ^</pre></div>
</div></details>

<details><summary>g.items меняется, а view (строка 13) смотрит на неё и используется дальше (строка 16); возьмите копию: view := g.items[0..1].clone(), или закончите с view раньше <span>— e256_arena_reset_callback.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:6: ошибка: g.items меняется, а view (строка 13) смотрит на неё и используется дальше (строка 16); возьмите копию: view := g.items[0..1].clone(), или закончите с view раньше
        f()
         ^</pre></div>
</div></details>

<details><summary>frame меняется, а text (строка 8) смотрит на неё и используется дальше (строка 10); возьмите копию: text := make(*frame).clone(), или закончите с text раньше <span>— e257_arena_returned_view_reset.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:5: ошибка: frame меняется, а text (строка 8) смотрит на неё и используется дальше (строка 10); возьмите копию: text := make(*frame).clone(), или закончите с text раньше
        frame.reset()
        ^</pre></div>
</div></details>

<details><summary>bad: арена g.mem передана для выделения памяти и одновременно меняется через g.mem; передайте один путь к ней <span>— e258_arena_global_alias.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:13:18: ошибка: bad: арена g.mem передана для выделения памяти и одновременно меняется через g.mem; передайте один путь к ней
        text := &amp;bad(*g.mem)
                     ^</pre></div>
</div></details>

<details><summary>bad: арена state.mem передана для выделения памяти и одновременно меняется через state; передайте один путь к ней <span>— e259_arena_argument_alias.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:13:9: ошибка: bad: арена state.mem передана для выделения памяти и одновременно меняется через state; передайте один путь к ней
        bad(*state.mem, *state)
            ^
пример.k:13:9: ошибка: bad: арена state.mem передана для выделения памяти и одновременно меняется через state.mem; передайте один путь к ней
        bad(*state.mem, *state)
            ^</pre></div>
</div></details>

<details><summary>frame меняется в parallel for, а круги идут на разных ядрах сразу: менять можно только своё — xs[i] (i — переменная цикла), x цикла for x in *xs или sum += (у каждого ядра своя часть суммы) <span>— e262_arena_parallel.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    frame: arena = {}
    parallel for i in 0..100 {
        title: string in frame = "{i}"
        assert(title.len &gt; 0)
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:9: ошибка: frame меняется в parallel for, а круги идут на разных ядрах сразу: менять можно только своё — xs[i] (i — переменная цикла), x цикла for x in *xs или sum += (у каждого ядра своя часть суммы)
            title: string in frame = "{i}"
            ^</pre></div>
</div></details>

<details><summary>frame меняется в parallel for, а круги идут на разных ядрах сразу: менять можно только своё — xs[i] (i — переменная цикла), x цикла for x in *xs или sum += (у каждого ядра своя часть суммы) <span>— e263_arena_parallel_call.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:15: ошибка: frame меняется в parallel for, а круги идут на разных ядрах сразу: менять можно только своё — xs[i] (i — переменная цикла), x цикла for x in *xs или sum += (у каждого ядра своя часть суммы)
            fill(*frame, i)
                  ^</pre></div>
</div></details>

<details><summary>frame меняется, а аргумент frame (строка 8) смотрит на неё и используется дальше (строка 8); возьмите копию: аргумент frame := frame.clone(), или закончите с аргумент frame раньше <span>— e264_arena_initializer_move.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun consume(memory: arena) -&gt; string {
    memory.reset();
    return "gone"
}

fun main() {
    frame: arena = {}
    title: string in frame = "a long prefix which needs the arena builder before the call: {consume(frame)}"
    assert(title.len &gt; 0)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:101: ошибка: frame меняется, а аргумент frame (строка 8) смотрит на неё и используется дальше (строка 8); возьмите копию: аргумент frame := frame.clone(), или закончите с аргумент frame раньше
        title: string in frame = "a long prefix which needs the arena builder before the call: {consume(frame)}"
                                                                                                        ^</pre></div>
</div></details>

<details><summary>p.memory меняется, а view (строка 8) смотрит на неё и используется дальше (строка 10); возьмите копию: view := p.title.clone(), или закончите с view раньше <span>— e265_arena_field_reset.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:7: ошибка: p.memory меняется, а view (строка 8) смотрит на неё и используется дальше (строка 10); возьмите копию: view := p.title.clone(), или закончите с view раньше
        p.memory.reset()
          ^</pre></div>
</div></details>

<details><summary>строка в арене: меняйте поле через структуру, чтобы сохранить привязку к её арене; передайте *p <span>— e267_arena_field_ref.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:15: ошибка: строка в арене: меняйте поле через структуру, чтобы сохранить привязку к её арене; передайте *p
        change(*p.title)
                  ^</pre></div>
</div></details>

<details><summary>saved живёт дольше, чем p.memory, на которую он смотрит (она освободится раньше); своя копия — p.title.clone() <span>— e268_arena_field_escape.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:10:19: ошибка: saved живёт дольше, чем p.memory, на которую он смотрит (она освободится раньше); своя копия — p.title.clone()
            saved = p.title
                      ^</pre></div>
</div></details>

<details><summary>p.title меняется, а saved (строка 12) смотрит на неё и используется дальше (строка 14); возьмите копию: saved := caption(&amp;p).clone(), или закончите с saved раньше <span>— e269_arena_field_returned_view.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:13:19: ошибка: p.title меняется, а saved (строка 12) смотрит на неё и используется дальше (строка 14); возьмите копию: saved := caption(&amp;p).clone(), или закончите с saved раньше
        p.memory.reset()
                      ^</pre></div>
</div></details>

<details><summary>labels.memory меняется, а аргумент labels (строка 14) смотрит на неё и используется дальше (строка 14); возьмите копию: аргумент labels := labels.clone(), или закончите с аргумент labels раньше <span>— e270_arena_field_initializer_callback.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:14:90: ошибка: labels.memory меняется, а аргумент labels (строка 14) смотрит на неё и используется дальше (строка 14); возьмите копию: аргумент labels := labels.clone(), или закончите с аргумент labels раньше
        labels.title = "long prefix which uses the arena builder before calling reset: {reset()}"
                                                                                             ^
пример.k:14:90: ошибка: labels.title меняется, а аргумент labels (строка 14) смотрит на неё и используется дальше (строка 14); возьмите копию: аргумент labels := labels.clone(), или закончите с аргумент labels раньше
        labels.title = "long prefix which uses the arena builder before calling reset: {reset()}"
                                                                                             ^</pre></div>
</div></details>

<details><summary>p меняется, а saved (строка 10) смотрит на неё и используется дальше (строка 12); возьмите копию: saved := p.title.clone(), или закончите с saved раньше <span>— e271_arena_field_move.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:11:13: ошибка: p меняется, а saved (строка 10) смотрит на неё и используется дальше (строка 12); возьмите копию: saved := p.title.clone(), или закончите с saved раньше
        consume(p)
                ^</pre></div>
</div></details>

<details><summary>арена memory — объявите её выше title: она освобождается после того, что в ней <span>— e272_arena_field_order.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Labels {
    title: string in memory;
    memory: arena
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:22: ошибка: арена memory — объявите её выше title: она освобождается после того, что в ней
        title: string in memory;
                         ^</pre></div>
</div></details>

<details><summary>labels.title меняется в parallel for, а круги идут на разных ядрах сразу: менять можно только своё — xs[i] (i — переменная цикла), x цикла for x in *xs или sum += (у каждого ядра своя часть суммы) <span>— e273_arena_field_parallel.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:29: ошибка: labels.title меняется в parallel for, а круги идут на разных ядрах сразу: менять можно только своё — xs[i] (i — переменная цикла), x цикла for x in *xs или sum += (у каждого ядра своя часть суммы)
            labels.title = "{i}"
                                ^</pre></div>
</div></details>

<details><summary>memory меняется в parallel for, а круги идут на разных ядрах сразу: менять можно только своё — xs[i] (i — переменная цикла), x цикла for x in *xs или sum += (у каждого ядра своя часть суммы) <span>— e274_arena_reserve_parallel.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    memory: arena = {}
    parallel for i in 0..10 {
        memory.reserve(1024)
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:23: ошибка: memory меняется в parallel for, а круги идут на разных ядрах сразу: менять можно только своё — xs[i] (i — переменная цикла), x цикла for x in *xs или sum += (у каждого ядра своя часть суммы)
            memory.reserve(1024)
                          ^</pre></div>
</div></details>

<details><summary>frame меняется, а text (строка 16) смотрит на неё и используется дальше (строка 18); возьмите копию: text := twice(*frame).clone(), или закончите с text раньше <span>— e275_arena_forwarded_return_reset.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:17:5: ошибка: frame меняется, а text (строка 16) смотрит на неё и используется дальше (строка 18); возьмите копию: text := twice(*frame).clone(), или закончите с text раньше
        frame.reset()
        ^</pre></div>
</div></details>

<details><summary>text меняется, а borrowed (строка 5) смотрит на неё и используется дальше (строка 7); возьмите копию: borrowed := string(text).clone(), или закончите с borrowed раньше <span>— e277_string_clear_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    text: string = "first"
    borrowed := &amp;string(text)
    text.clear()
    fmt.println(borrowed)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:5: ошибка: text меняется, а borrowed (строка 5) смотрит на неё и используется дальше (строка 7); возьмите копию: borrowed := string(text).clone(), или закончите с borrowed раньше
        text.clear()
        ^</pre></div>
</div></details>

<details><summary>text меняется, а borrowed (строка 5) смотрит на неё и используется дальше (строка 7); возьмите копию: borrowed := string(text).clone(), или закончите с borrowed раньше <span>— e278_string_reserve_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    text: string = "first"
    borrowed := &amp;string(text)
    text.reserve(1000)
    fmt.println(borrowed)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:5: ошибка: text меняется, а borrowed (строка 5) смотрит на неё и используется дальше (строка 7); возьмите копию: borrowed := string(text).clone(), или закончите с borrowed раньше
        text.reserve(1000)
        ^</pre></div>
</div></details>

<details><summary>эта строка только читается (параметр &amp;string, кусок s[a..b]) — .clear нельзя; своя копия: m: string = ..., параметр, который меняют: *string <span>— e279_string_clear_readonly.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun modify(text: &amp;string) {
    text.clear()
}

fun main() {
    modify("read only")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:10: ошибка: эта строка только читается (параметр &amp;string, кусок s[a..b]) — .clear нельзя; своя копия: m: string = ..., параметр, который меняют: *string
        text.clear()
             ^</pre></div>
</div></details>

<details><summary>эта строка только читается (параметр &amp;string, кусок s[a..b]) — .clear нельзя; своя копия: m: string = ..., параметр, который меняют: *string <span>— e280_string_clear_arena.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    memory: arena = {}
    text: string in memory = "read only"
    text.clear()
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:10: ошибка: эта строка только читается (параметр &amp;string, кусок s[a..b]) — .clear нельзя; своя копия: m: string = ..., параметр, который меняют: *string
        text.clear()
             ^</pre></div>
</div></details>

<details><summary>json.Raw требует import "std:json" <span>— e342_json_raw_import.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    value: json.Raw = {};
    _ = value
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:12: ошибка: json.Raw требует import "std:json"
        value: json.Raw = {};
               ^</pre></div>
</div></details>

<details><summary>json.Raw не принимает параметры типа <span>— e343_json_raw_params.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:json"

fun main() {
    value: json.Raw[int] = {};
    _ = value
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:12: ошибка: json.Raw не принимает параметры типа
        value: json.Raw[int] = {};
               ^</pre></div>
</div></details>

<details><summary>a уже забран в b (строка 3); если a ещё нужен — b := a.clone() <span>— e350_fixed_container_move.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: list[int] = {1}
    b := a
    assert(b.len == 1)
    assert(a.len == 1)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:12: ошибка: a уже забран в b (строка 3); если a ещё нужен — b := a.clone()
        assert(a.len == 1)
               ^</pre></div>
</div></details>

<details><summary>a меняется, а b (строка 3) смотрит на неё и используется дальше (строка 5); возьмите копию: b := a.clone(), или закончите с b раньше <span>— e351_explicit_view_changed.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := "Ada".clone()
    b := &amp;a
    a.clear()
    assert(b == "Ada")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:5: ошибка: a меняется, а b (строка 3) смотрит на неё и используется дальше (строка 5); возьмите копию: b := a.clone(), или закончите с b раньше
        a.clear()
        ^</pre></div>
</div></details>

<details><summary>заимствование требует результат, который ссылается только на заимствованные параметры или статические данные: копия (.clone()) <span>— e352_invalid_view_result.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun make() -&gt; &amp;string {
    return "fresh".clone()
}

fun main() {
    _ = make()
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:5: ошибка: заимствование требует результат, который ссылается только на заимствованные параметры или статические данные: копия (.clone())
    fun make() -&gt; &amp;string {
        ^
пример.k:2:25: ошибка: возвращается вид на значение, которое освободится здесь; верните string (своя строка)
        return "fresh".clone()
                            ^</pre></div>
</div></details>

<details><summary>a уже забран в b (строка 9); если a ещё нужен — b := a.clone() <span>— e353_drop_still_moves.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct File {
    fd: int
}

@drop fun close(f: *File) {}

fun main() {
    a := File{fd: 7}
    b := a
    assert(b.fd == 7 &amp;&amp; a.fd == 7)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:10:25: ошибка: a уже забран в b (строка 9); если a ещё нужен — b := a.clone()
        assert(b.fd == 7 &amp;&amp; a.fd == 7)
                            ^</pre></div>
</div></details>

<details><summary>для чтения используйте part := &amp;source либо part: &amp;T <span>— e354_bad_view.k</span></summary><div class="inner">
<p>Malformed contextual view declarations must report errors, never dereference the null statement returned by parser recovery.</p>
<div class="code"><pre class="k">fun main() {
    a := "Ada".clone()
    view int list, := a
    assert(b == a)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:5: ошибка: для чтения используйте part := &amp;source либо part: &amp;T
        view int list, := a
        ^
пример.k:3:10: ошибка: сначала имя, потом тип: list: int
        view int list, := a
             ^
пример.k:3:5: ошибка: view: одно имя и значение — part := &amp;source
        view int list, := a
        ^</pre></div>
</div></details>

<details><summary>заимствование требует результат, который ссылается только на заимствованные параметры или статические данные: новая строка <span>— e355_view_local_escape.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun invalid() -&gt; &amp;string {
    source := "Ada".clone()
    part: &amp;string = &amp;source
    return part
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:5: ошибка: заимствование требует результат, который ссылается только на заимствованные параметры или статические данные: новая строка
    fun invalid() -&gt; &amp;string {
        ^
пример.k:4:12: ошибка: invalid вернула бы string, который смотрит на source — её локальную переменную, она освободится при выходе; верните string
        return part
               ^</pre></div>
</div></details>

<details><summary>rows меняется, а name (строка 7) смотрит на неё и используется дальше (строка 9); возьмите копию: name := rows[0].name.clone(), или закончите с name раньше <span>— e356_indexed_string_loan.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Row {
    name: string
}

fun main() {
    rows: list[Row] = {{name: "wire"}}
    name := rows[0].name
    rows.clear()
    assert(name == "wire")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:5: ошибка: rows меняется, а name (строка 7) смотрит на неё и используется дальше (строка 9); возьмите копию: name := rows[0].name.clone(), или закончите с name раньше
        rows.clear()
        ^</pre></div>
</div></details>

<details><summary>clean смотрел бы на значение, которое освободится в конце строки; своя копия — strings.trim(strings.replace(" a;b ", ";", ",")).clone() <span>— e357_explicit_temporary_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:strings"

fun main() {
    clean := &amp;strings.trim(strings.replace(" a;b ", ";", ","))
    assert(clean == "a,b")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:27: ошибка: clean смотрел бы на значение, которое освободится в конце строки; своя копия — strings.trim(strings.replace(" a;b ", ";", ",")).clone()
        clean := &amp;strings.trim(strings.replace(" a;b ", ";", ","))
                              ^</pre></div>
</div></details>

<details><summary>value уже забран в choose(...) (строка 12): там value: Owner; если value ещё нужен — передайте value.clone() <span>— e358_choice_effect_order.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:40: ошибка: value уже забран в choose(...) (строка 12): там value: Owner; если value ещё нужен — передайте value.clone()
        x := (choose(value) ? 148 : 100) * value.scale
                                           ^</pre></div>
</div></details>

<details><summary>разные типы: int и f32 (приведение — int(x), f32(x) ...) <span>— e359_choice_typed_integers.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    left, right := 148, 100
    scale: f32 = 2
    cond := true
    x := (cond ? left : right) * scale
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:32: ошибка: разные типы: int и f32 (приведение — int(x), f32(x) ...)
        x := (cond ? left : right) * scale
                                   ^</pre></div>
</div></details>

<details><summary>байт добавляют через text.push(u8(значение)); push_byte у строки нет <span>— e360_string_byte_hint.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    text: string = {}
    text.push_byte(65)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:10: ошибка: байт добавляют через text.push(u8(значение)); push_byte у строки нет
        text.push_byte(65)
             ^</pre></div>
</div></details>

<details><summary>нет пакета private_zero/library: нет папки или файла .k ./private_zero/library <span>— e361_private_named_literal.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "private_zero/library"

fun main() {
    _ = library.Hidden{text: "forbidden"}
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:1: ошибка: нет пакета private_zero/library: нет папки или файла .k ./private_zero/library
    import "private_zero/library"
    ^</pre></div>
</div></details>

<details><summary>нет пакета private_zero/library: нет папки или файла .k ./private_zero/library <span>— e362_private_positional_literal.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "private_zero/library"

fun main() {
    _ = library.Hidden{"forbidden", 1}
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:1: ошибка: нет пакета private_zero/library: нет папки или файла .k ./private_zero/library
    import "private_zero/library"
    ^</pre></div>
</div></details>

<details><summary>нет пакета private_zero/library: нет папки или файла .k ./private_zero/library <span>— e363_private_field_access.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "private_zero/library"

fun main() {
    value := library.Hidden{};
    _ = value.text
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:1: ошибка: нет пакета private_zero/library: нет папки или файла .k ./private_zero/library
    import "private_zero/library"
    ^</pre></div>
</div></details>

<details><summary>слева 3 имён, а справа одно значение типа int, int <span>— e364_result_case_arity.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:9: ошибка: слева 3 имён, а справа одно значение типа int, int
            a, b, c := result_value;
            ^</pre></div>
</div></details>

<details><summary>source меняется, а text (строка 9) смотрит на неё и используется дальше (строка 11); возьмите копию: text := result_value.clone(), или закончите с text раньше <span>— e365_result_case_view_loan.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:10:9: ошибка: source меняется, а text (строка 9) смотрит на неё и используется дальше (строка 11); возьмите копию: text := result_value.clone(), или закончите с text раньше
            source.clear();
            ^</pre></div>
</div></details>

<details><summary>none — ключевое слово, выберите другое имя <span>— e366_keyword_none.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    none: bool[17]
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:5: ошибка: none — ключевое слово, выберите другое имя
        none: bool[17]
        ^</pre></div>
</div></details>

<details><summary>return — ключевое слово, выберите другое имя <span>— e367_keyword_parameter.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun f(return: int) {}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:7: ошибка: return — ключевое слово, выберите другое имя
    fun f(return: int) {}
          ^</pre></div>
</div></details>

<details><summary>if — ключевое слово, выберите другое имя <span>— e368_keyword_field.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Value {
    if: int
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:5: ошибка: if — ключевое слово, выберите другое имя
        if: int
        ^</pre></div>
</div></details>

<details><summary>switch — ключевое слово, выберите другое имя <span>— e369_keyword_declaration.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun switch () {}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:5: ошибка: switch — ключевое слово, выберите другое имя
    fun switch () {}
        ^</pre></div>
</div></details>

<details><summary>values меняется, а ref (строка 3) смотрит на неё и используется дальше (строка 5); возьмите копию: ref: int = ..., или закончите с ref раньше <span>— e370_local_ref_reallocation.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    values: list[int] = {1}
    ref := *values[0]
    values.clear()
    assert(ref == 1)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:5: ошибка: values меняется, а ref (строка 3) смотрит на неё и используется дальше (строка 5); возьмите копию: ref: int = ..., или закончите с ref раньше
        values.clear()
        ^</pre></div>
</div></details>

<details><summary>values меняется, а ref (строка 3) смотрит на неё и используется дальше (строка 5); возьмите копию: ref: int = ..., или закончите с ref раньше <span>— e371_local_ref_write_lifetime.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    values: list[int] = {1}
    ref := *values[0]
    values.clear()
    ref = 2
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:5: ошибка: values меняется, а ref (строка 3) смотрит на неё и используется дальше (строка 5); возьмите копию: ref: int = ..., или закончите с ref раньше
        values.clear()
        ^</pre></div>
</div></details>

<details><summary>values[...] меняется, а first (строка 3) смотрит на неё и используется дальше (строка 6); возьмите копию: first: int = ..., или закончите с first раньше <span>— e372_local_ref_overlap.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    values: list[int] = {1}
    first := *values[0]
    second := *values[0]
    second = 3
    assert(first == 3)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:22: ошибка: values[...] меняется, а first (строка 3) смотрит на неё и используется дальше (строка 6); возьмите копию: first: int = ..., или закончите с first раньше
        second := *values[0]
                         ^
пример.k:5:15: ошибка: values[...] меняется, а first (строка 3) смотрит на неё и используется дальше (строка 6); возьмите копию: first: int = ..., или закончите с first раньше
        second = 3
                  ^</pre></div>
</div></details>

<details><summary>values[...] нельзя менять: values — параметр только для чтения (values: *list[int] — чтобы менять) <span>— e373_local_ref_readonly.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun read(values: &amp;list[int]) {
    ref := *values[0];
    ref = 2
}

fun main() {
    values: list[int] = {1};
    read(&amp;values)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:19: ошибка: values[...] нельзя менять: values — параметр только для чтения (values: *list[int] — чтобы менять)
        ref := *values[0];
                      ^</pre></div>
</div></details>

<details><summary>resize меняет длину values (push, пример.k:3), а это часть чужого списка: её длина — не своя; дайте весь список или копию — .clone() <span>— e374_local_ref_resize_effect.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun resize(values: *list[int]) {
    ref := *values;
    ref.push(2)
}

fun main() {
    values: list[int] = {1};
    resize(*values[..])
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:19: ошибка: resize меняет длину values (push, пример.k:3), а это часть чужого списка: её длина — не своя; дайте весь список или копию — .clone()
        resize(*values[..])
                      ^</pre></div>
</div></details>

<details><summary>values меняется, а ref (строка 5) смотрит на неё и используется дальше (строка 7); возьмите копию: ref: int = ..., или закончите с ref раньше <span>— e375_local_ref_arena_reset.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    memory: arena
    values: list[int] in memory
    values.push(1)
    ref := *values[0]
    memory.reset()
    assert(ref == 1)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:17: ошибка: values меняется, а ref (строка 5) смотрит на неё и используется дальше (строка 7); возьмите копию: ref: int = ..., или закончите с ref раньше
        memory.reset()
                    ^</pre></div>
</div></details>

<details><summary>заимствование требует результат, который ссылается только на заимствованные параметры или статические данные: новый список <span>— e376_local_ref_escape.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun dangling() -&gt; &amp;int {
    values: list[int] = {1}
    ref := *values[0]
    return ref
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:5: ошибка: заимствование требует результат, который ссылается только на заимствованные параметры или статические данные: новый список
    fun dangling() -&gt; &amp;int {
        ^
пример.k:4:12: ошибка: dangling вернула бы string, который смотрит на values[...] — её локальную переменную, она освободится при выходе; верните string
        return ref
               ^</pre></div>
</div></details>

<details><summary>value меняется, а name (строка 4) смотрит на неё и используется дальше (строка 6); возьмите копию: name := ref.clone(), или закончите с name раньше <span>— e377_local_ref_read_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    value: string = "owned"
    ref := *value
    name := &amp;ref
    ref.clear()
    assert(name.len == 5)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:5: ошибка: value меняется, а name (строка 4) смотрит на неё и используется дальше (строка 6); возьмите копию: name := ref.clone(), или закончите с name раньше
        ref.clear()
        ^</pre></div>
</div></details>

<details><summary>read меняет dir, а этот аргумент смотрит на dir — то же значение (его могут освободить, пока его читают); передайте копию: .clone() <span>— e378_view_literal_alias.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:10: ошибка: read меняет dir, а этот аргумент смотрит на dir — то же значение (его могут освободить, пока его читают); передайте копию: .clone()
        read({dir: dir}, *dir)
             ^</pre></div>
</div></details>

<details><summary>dir меняется, а аргумент {dir: dir} (строка 16) смотрит на неё и используется дальше (строка 16); возьмите копию: аргумент {dir: dir} := {dir: dir}.clone(), или закончите с аргумент {dir: dir} раньше <span>— e379_view_literal_later_effect.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:16:27: ошибка: dir меняется, а аргумент {dir: dir} (строка 16) смотрит на неё и используется дальше (строка 16); возьмите копию: аргумент {dir: dir} := {dir: dir}.clone(), или закончите с аргумент {dir: dir} раньше
        read({dir: dir}, clear(*dir))
                              ^</pre></div>
</div></details>

<details><summary>нет пакета view_literal/core: нет папки или файла .k ./view_literal/core <span>— e380_view_literal_result_loan.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "view_literal/core"

fun main() {
    dir: string = "dir"
    part := core.directory({dir: dir})
    dir.clear()
    assert(part.len == 3)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:1: ошибка: нет пакета view_literal/core: нет папки или файла .k ./view_literal/core
    import "view_literal/core"
    ^</pre></div>
</div></details>

<details><summary>borrow возвращает вид на config: передайте выровненное существующее значение, а не временное <span>— e381_view_literal_address_escape.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:10:23: ошибка: borrow возвращает вид на config: передайте выровненное существующее значение, а не временное
        result := &amp;borrow({count: 1});
                          ^
пример.k:10:22: ошибка: result смотрел бы на значение, которое освободится в конце строки; оставьте его у себя: result: &amp;Config = ... (своя копия)
        result := &amp;borrow({count: 1});
                         ^</pre></div>
</div></details>

<details><summary>нужен &amp;list[string], а здесь list[string] <span>— e382_view_literal_array_escape.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:19: ошибка: нужен &amp;list[string], а здесь list[string]
        return config.names
                      ^
пример.k:11:21: ошибка: result смотрел бы на значение, которое освободится в конце строки; оставьте его у себя: result := xs[a..b].clone() (своя копия)
        result := &amp;names({names: {dir}});
                        ^</pre></div>
</div></details>

<details><summary>asm: «ошибка» отсутствует в списке операндов <span>— e384_asm_operands.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a: u64
    unsafe {
        asm(a) {
            "nop # Пример\t{ошибка}"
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:29: ошибка: asm: «ошибка» отсутствует в списке операндов
                "nop # Пример\t{ошибка}"
                                ^
пример.k:7:20: ошибка: asm: операнд «a» указан дважды
            asm(a, out a) {
                       ^
пример.k:10:17: ошибка: asm: выход «a» не указан в тексте инструкций
            asm(out a) {
                    ^
пример.k:14:21: ошибка: asm: внутри {…} нужно имя из списка операндов
                "nop # {a + 1}"
                        ^
пример.k:17:20: ошибка: asm: лишняя «}», для буквальной скобки напишите «}}»
                "nop # }"
                       ^
пример.k:20:17: ошибка: asm: нулевой байт в инструкции
                "nop\0"
                    ^</pre></div>
</div></details>

<details><summary>asm — только внутри unsafe { ... }: компилятор тут не может проверить память <span>— e384_asm_types.k</span></summary><div class="inner">
<div class="box note"><div class="h">Нативная среда</div><pre>Нужен нативный запуск: тест помечен «не для: web».</pre></div>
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:5: ошибка: asm — только внутри unsafe { ... }: компилятор тут не может проверить память
        asm() {
        ^
пример.k:8:17: ошибка: здесь нужно место (переменная, поле, элемент), а это значение
            asm(out fixed) {
                    ^
пример.k:11:13: ошибка: asm: «text» имеет тип &amp;string; нужен целый тип, указатель, f32 или f64
            asm(text) {
                ^</pre></div>
</div></details>

<details><summary>по каналу — своё: map[int, ptr[int]] нельзя передать между потоками (map[int, ptr[int]] (значение) → сырой указатель ptr[int]) <span>— e387_chan_nested_pointer.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    queue := chan[map[int, ptr[int]]](1)
    _ = queue
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:14: ошибка: по каналу — своё: map[int, ptr[int]] нельзя передать между потоками (map[int, ptr[int]] (значение) → сырой указатель ptr[int])
        queue := chan[map[int, ptr[int]]](1)
                 ^</pre></div>
</div></details>

<details><summary>в mutex — своё: box[Record] нельзя передать между потоками (box[Record] → Record.address → сырой указатель ptr[int]) <span>— e387_mutex_nested_pointer.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Record {
    address: ptr[int]
}

fun main() {
    record: box[Record]
    protected := mutex[box[Record]](record)
    _ = protected
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:18: ошибка: в mutex — своё: box[Record] нельзя передать между потоками (box[Record] → Record.address → сырой указатель ptr[int])
        protected := mutex[box[Record]](record)
                     ^</pre></div>
</div></details>

<details><summary>в shared — своё: Snapshot нельзя передать между потоками (Snapshot.address → сырой указатель ptr[int]) <span>— e387_shared_forward_payload.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Registry {
    snapshot: shared[Snapshot]
}

struct Snapshot {
    address: ptr[int]
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:15: ошибка: в shared — своё: Snapshot нельзя передать между потоками (Snapshot.address → сырой указатель ptr[int])
        snapshot: shared[Snapshot]
                  ^</pre></div>
</div></details>

<details><summary>в task — своё: Address[int] нельзя передать между потоками (Address[int].pointer → сырой указатель ptr[int]) <span>— e387_task_handle_nested_pointer.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Address[T] {
    pointer: ptr[T]
}

fun main() {
    job: task[Address[int]]
    _ = job
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:10: ошибка: в task — своё: Address[int] нельзя передать между потоками (Address[int].pointer → сырой указатель ptr[int])
        job: task[Address[int]]
             ^</pre></div>
</div></details>

<details><summary>consume идёт в задачу: Envelope нельзя передать между потоками (Envelope.records → list[Record?] → Record? → Record.address → сырой указатель ptr[int]) <span>— e387_task_nested_pointer_argument.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:16:5: ошибка: consume идёт в задачу: Envelope нельзя передать между потоками (Envelope.records → list[Record?] → Record? → Record.address → сырой указатель ptr[int])
        task consume(envelope)
        ^
пример.k:17:14: ошибка: по каналу — своё: list[Envelope] нельзя передать между потоками (list[Envelope] → Envelope.records → list[Record?] → Record? → Record.address → сырой указатель ptr[int])
        queue := chan[list[Envelope]](1)
                 ^</pre></div>
</div></details>

<details><summary>result идёт в задачу: результат int or Address нельзя передать между потоками (int or Address (fail) → Address.pointer → сырой указатель ptr[int]) <span>— e387_task_nested_pointer_result.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:10:12: ошибка: result идёт в задачу: результат int or Address нельзя передать между потоками (int or Address (fail) → Address.pointer → сырой указатель ptr[int])
        job := task result()
               ^</pre></div>
</div></details>

<details><summary>consume идёт в поток: Value нельзя передать между потоками (Value (Address) → Address.pointer → сырой указатель ptr[int]) <span>— e387_thread_nested_pointer_argument.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:18:15: ошибка: consume идёт в поток: Value нельзя передать между потоками (Value (Address) → Address.pointer → сырой указатель ptr[int])
        worker := thread consume(value)
                  ^
пример.k:20:13: ошибка: в thread — своё: Value нельзя передать между потоками (Value (Address) → Address.pointer → сырой указатель ptr[int])
        future: thread[Value]
                ^</pre></div>
</div></details>

<details><summary>result идёт в поток: результат ptr[int][2] нельзя передать между потоками (ptr[int][2] → сырой указатель ptr[int]) <span>— e387_thread_nested_pointer_result.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:thread"

fun result() -&gt; (ptr[int])[2] {
    addresses: (ptr[int])[2]
    return addresses
}

fun main() {
    worker := thread result()
    _ = worker
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:15: ошибка: result идёт в поток: результат ptr[int][2] нельзя передать между потоками (ptr[int][2] → сырой указатель ptr[int])
        worker := thread result()
                  ^</pre></div>
</div></details>

<details><summary>consume идёт в задачу, а (через notify) берёт глобальную переменную last_number (строка 9): два потока — гонка данных; передайте значение аргументом и верните результат <span>— e387_worker_destructor_global.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:21:5: ошибка: consume идёт в задачу, а (через notify) берёт глобальную переменную last_number (строка 9): два потока — гонка данных; передайте значение аргументом и верните результат
        task consume(envelope)
        ^
пример.k:21:5: ошибка: consume идёт в задачу: Envelope нельзя передать между потоками (Envelope.receipts → list[Receipt] → деструктор notify обращается к изменяемой глобальной переменной last_number)
        task consume(envelope)
        ^</pre></div>
</div></details>

<details><summary>selected в parallel for, а (через read_counter) берёт изменяемую глобальную counter (строка 4): её делили бы ядра; передайте значение аргументом <span>— e388_parallel_callback_global.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:16:28: ошибка: selected в parallel for, а (через read_counter) берёт изменяемую глобальную counter (строка 4): её делили бы ядра; передайте значение аргументом
                sum += callback(i)
                               ^</pre></div>
</div></details>

<details><summary>read_counter в parallel for, а берёт изменяемую глобальную counter (строка 4): её делили бы ядра; передайте значение аргументом <span>— e388_parallel_callback_unknown.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:10:24: ошибка: read_counter в parallel for, а берёт изменяемую глобальную counter (строка 4): её делили бы ядра; передайте значение аргументом
            sum += callback(i)
                           ^</pre></div>
</div></details>

<details><summary>clear_list в parallel for, а (через verify_receipt) берёт изменяемую глобальную expected (строка 9): её делили бы ядра; передайте значение аргументом <span>— e389_parallel_collection_cleanup.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:45:19: ошибка: clear_list в parallel for, а (через verify_receipt) берёт изменяемую глобальную expected (строка 9): её делили бы ядра; передайте значение аргументом
            clear_list(*batch)
                      ^
пример.k:46:18: ошибка: clear_map в parallel for, а (через verify_receipt) берёт изменяемую глобальную expected (строка 9): её делили бы ядра; передайте значение аргументом
            clear_map(*batch)
                     ^
пример.k:47:19: ошибка: clear_pool в parallel for, а (через verify_receipt) берёт изменяемую глобальную expected (строка 9): её делили бы ядра; передайте значение аргументом
            clear_pool(*batch)
                      ^
пример.k:48:20: ошибка: reset_arena в parallel for, а (через verify_receipt) берёт изменяемую глобальную expected (строка 9): её делили бы ядра; передайте значение аргументом
            reset_arena(*batch)
                       ^</pre></div>
</div></details>

<details><summary>replace в parallel for, а (через verify_receipt) берёт изменяемую глобальную expected (строка 9): её делили бы ядра; передайте значение аргументом <span>— e389_parallel_replacement_cleanup.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:19:16: ошибка: replace в parallel for, а (через verify_receipt) берёт изменяемую глобальную expected (строка 9): её делили бы ядра; передайте значение аргументом
            replace(*receipt)
                   ^</pre></div>
</div></details>

<details><summary>verify_receipt в parallel for, а берёт изменяемую глобальную expected (строка 9): её делили бы ядра; передайте значение аргументом <span>— e389_parallel_temporary_cleanup.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:18:25: ошибка: verify_receipt в parallel for, а берёт изменяемую глобальную expected (строка 9): её делили бы ядра; передайте значение аргументом
            _ = make_receipt(i + 7)
                            ^</pre></div>
</div></details>

<details><summary>worker идёт в поток, а (через prepare → verify_receipt) берёт глобальную переменную expected (строка 9): два потока — гонка данных; передайте значение аргументом и верните результат <span>— e389_worker_local_cleanup.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:26:12: ошибка: worker идёт в поток, а (через prepare → verify_receipt) берёт глобальную переменную expected (строка 9): два потока — гонка данных; передайте значение аргументом и верните результат
        job := thread worker()
               ^</pre></div>
</div></details>

<details><summary>write: rows[0][..i] и rows[index(*i)][i..] могут задеть один элемент, а меняются обе; две части одного списка в одном вызове — только те, что не пересекаются: границы-числа (xs[0..2], xs[2..4]) или конец одной — начало другой (xs[..i], xs[i..]) <span>— e400_slice_bound_alias.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:17:10: ошибка: write: rows[0][..i] и rows[index(*i)][i..] могут задеть один элемент, а меняются обе; две части одного списка в одном вызове — только те, что не пересекаются: границы-числа (xs[0..2], xs[2..4]) или конец одной — начало другой (xs[..i], xs[i..])
        write(*rows[0][..i], *rows[index(*i)][i..])
             ^</pre></div>
</div></details>

<details><summary>write: xs[..cut] и xs[cut..] могут задеть один элемент, а меняются обе; две части одного списка в одном вызове — только те, что не пересекаются: границы-числа (xs[0..2], xs[2..4]) или конец одной — начало другой (xs[..i], xs[i..]) <span>— e401_slice_bound_intermediate.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:14:10: ошибка: write: xs[..cut] и xs[cut..] могут задеть один элемент, а меняются обе; две части одного списка в одном вызове — только те, что не пересекаются: границы-числа (xs[0..2], xs[2..4]) или конец одной — начало другой (xs[..i], xs[i..])
        write(*xs[..cut], change(*cut), *xs[cut..])
             ^</pre></div>
</div></details>

<details><summary>group может ждать внутри lock. Выйдите из lock перед ожиданием <span>— e404_group_wait_in_lock.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:9: ошибка: group может ждать внутри lock. Выйдите из lock перед ожиданием
            group {
            ^
пример.k:15:23: ошибка: start_and_join может ждать внутри lock (операция group в start_and_join). Выйдите из lock перед вызовом
            start_and_join()
                          ^</pre></div>
</div></details>

<details><summary>add меняет vals[...], а этот аргумент смотрит на vals — то же значение (его могут освободить, пока его читают); передайте копию: .clone() <span>— e410_overlap_read.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun add(dst: *list[int], src: &amp;list[int]) {
    dst[0] += src[0]
}

fun main() {
    vals: list[int] = {1, 2, 3}
    add(*vals[0..2], vals[1..3])
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:26: ошибка: add меняет vals[...], а этот аргумент смотрит на vals — то же значение (его могут освободить, пока его читают); передайте копию: .clone()
        add(*vals[0..2], vals[1..3])
                             ^
пример.k:7:26: ошибка: add меняет vals[...][...], а этот аргумент смотрит на vals — то же значение (его могут освободить, пока его читают); передайте копию: .clone()
        add(*vals[0..2], vals[1..3])
                             ^</pre></div>
</div></details>

<details><summary>xs меняется, а аргумент xs (строка 12) смотрит на неё и используется дальше (строка 12); возьмите копию: аргумент xs := xs.clone(), или закончите с аргумент xs раньше <span>— e411_map_callback_factory.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:27: ошибка: xs меняется, а аргумент xs (строка 12) смотрит на неё и используется дальше (строка 12); возьмите копию: аргумент xs := xs.clone(), или закончите с аргумент xs раньше
        values := xs.map(reset())
                              ^</pre></div>
</div></details>

<details><summary>values.map меняет values, а этот аргумент смотрит на values — то же значение (его могут освободить, пока его читают); передайте копию: .clone() <span>— e412_map_source_mutation.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:10:15: ошибка: values.map меняет values, а этот аргумент смотрит на values — то же значение (его могут освободить, пока его читают); передайте копию: .clone()
        mapped := values.map(edit)
                  ^
пример.k:10:25: ошибка: values меняется, а аргумент values (строка 10) смотрит на неё и используется дальше (строка 10); возьмите копию: аргумент values := values.clone(), или закончите с аргумент values раньше
        mapped := values.map(edit)
                            ^</pre></div>
</div></details>

<details><summary>после «?» ожидается выражение в «условие ? а : б». Для передачи ошибки или none пишите «f()?» без пробела <span>— e414_suffix_space.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun value() -&gt; int or string = ok 5

fun forward() -&gt; int or string {
    n := value() ?
    return ok n
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:18: ошибка: после «?» ожидается выражение в «условие ? а : б». Для передачи ошибки или none пишите «f()?» без пробела
        n := value() ?
                     ^</pre></div>
</div></details>

<details><summary>ветки разного типа: int? и &amp;string <span>— e415_optional_branches.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun invalid(flag: bool) -&gt; int? = flag ? none : "wrong"

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:40: ошибка: ветки разного типа: int? и &amp;string
    fun invalid(flag: bool) -&gt; int? = flag ? none : "wrong"
                                           ^</pre></div>
</div></details>

<details><summary>в import (...) нужен путь в кавычках, например "std:fmt" или имя "пакет" <span>— e416_import_group_path.k</span></summary><div class="inner">
<div class="code"><pre class="k">import (
    "std:fmt"
    math
)

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:5: ошибка: в import (...) нужен путь в кавычках, например "std:fmt" или имя "пакет"
        math
        ^</pre></div>
</div></details>

<details><summary>в import (...) разделите пакеты переносом строки или запятой <span>— e417_import_group_separator.k</span></summary><div class="inner">
<div class="code"><pre class="k">import ("std:fmt" "std:math")

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:19: ошибка: в import (...) разделите пакеты переносом строки или запятой
    import ("std:fmt" "std:math")
                      ^</pre></div>
</div></details>

<details><summary>нужна «)» в конце группы import <span>— e418_import_group_unclosed.k</span></summary><div class="inner">
<div class="code"><pre class="k">import (
    "std:fmt"

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:5: ошибка: нужна «)» в конце группы import
    fun main() {}
        ^</pre></div>
</div></details>

<details><summary>перед тернарным «?» нужен пробел. Пишите «условие ? (а) : б» <span>— e419_parenthesized_ternary.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun choose(flag: bool) -&gt; int or string {
    return flag?(ok (3 + 7)) : (fail "missing")
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:16: ошибка: перед тернарным «?» нужен пробел. Пишите «условие ? (а) : б»
        return flag?(ok (3 + 7)) : (fail "missing")
                   ^</pre></div>
</div></details>

<details><summary>нужен int or string, а здесь int. Для успеха пишите «= ok значение» <span>— e420_untagged_expression.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun bad() -&gt; int or string = 7

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:30: ошибка: нужен int or string, а здесь int. Для успеха пишите «= ok значение»
    fun bad() -&gt; int or string = 7
                                 ^</pre></div>
</div></details>

<details><summary>нужен int or string, а здесь string. Для ошибки пишите «return fail ошибка» <span>— e421_untagged_failure.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun bad(message: string) -&gt; int or string {
    return message
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:12: ошибка: нужен int or string, а здесь string. Для ошибки пишите «return fail ошибка»
        return message
               ^</pre></div>
</div></details>

<details><summary>«?.» ожидает T?, здесь Cell or string. Чтобы передать ошибку, пишите «(read(...)?).count» <span>— e422_result_optional_field.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Cell {
    count: int
}

fun read() -&gt; Cell or string = ok Cell{count: 1}

fun count() -&gt; int or string {
    return ok read()?.count
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:23: ошибка: «?.» ожидает T?, здесь Cell or string. Чтобы передать ошибку, пишите «(read(...)?).count»
        return ok read()?.count
                          ^</pre></div>
</div></details>

<details><summary>std:db: у Player нужен первичный ключ id: int <span>— e423_db_bad_id.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:21: ошибка: std:db: у Player нужен первичный ключ id: int
        game: Game = db.open("test.db")?
                        ^
пример.k:13:15: ошибка: std:db: у Player нужен первичный ключ id: int
        game.close()?
                  ^
пример.k:13:15: ошибка: close[S = Game]: std:db: у Player нужен первичный ключ id: int
        game.close()?
                  ^
  там: std:db.k:359:13
        link := source(game)?
                ^
std:db.k:307:12: ошибка: open[S = Game]: std:db: у Player нужен первичный ключ id: int
        return open(Config{path: path.clone(), cache_mb: cache_mb, durable: durable, create: create})
               ^
  там: std:db.k:338:5
        attach(*game, &amp;link, true)?
        ^</pre></div>
</div></details>

<details><summary>нужен db.Column[Player, string], а здесь db.Column[Player, int] <span>— e424_db_bad_column.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:35: ошибка: нужен db.Column[Player, string], а здесь db.Column[Player, int]
        _ = game.players.where(p -&gt; p.coins == "5").count()?
                                      ^</pre></div>
</div></details>

<details><summary>std:db: у Player нет колонки missing <span>— e425_db_unknown_column.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:36: ошибка: std:db: у Player нет колонки missing
        _ = game.players.select(p -&gt; p.missing).all()?
                                       ^
пример.k:15:45: ошибка: у int нет операции .all(); нужна функция all с подходящим первым параметром
        _ = game.players.select(p -&gt; p.missing).all()?
                                                ^
пример.k:15:50: ошибка: or break / or continue / or return — после T? или (T, err), а здесь int
        _ = game.players.select(p -&gt; p.missing).all()?
                                                     ^</pre></div>
</div></details>

<details><summary>std:db: правая часть сравнения не должна зависеть от строки <span>— e426_db_bad_predicate.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:46: ошибка: std:db: правая часть сравнения не должна зависеть от строки
        _ = game.players.where(p -&gt; p.coins == p.id).count()?
                                                 ^
пример.k:15:50: ошибка: у int нет операции .count(); нужна функция count с подходящим первым параметром
        _ = game.players.where(p -&gt; p.coins == p.id).count()?
                                                     ^
пример.k:15:57: ошибка: or break / or continue / or return — после T? или (T, err), а здесь int
        _ = game.players.where(p -&gt; p.coins == p.id).count()?
                                                            ^</pre></div>
</div></details>

<details><summary>std:db: .sum требует числовую колонку <span>— e427_db_bad_score.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:33: ошибка: std:db: .sum требует числовую колонку
        _ = game.players.sum(p -&gt; p.name)?
                                    ^
пример.k:15:38: ошибка: or break / or continue / or return — после T? или (T, err), а здесь int
        _ = game.players.sum(p -&gt; p.name)?
                                         ^</pre></div>
</div></details>

<details><summary>лямбда с захватом amount допустима только как непосредственный аргумент функции <span>— e428_arrow_capture_outlives.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    amount := 5
    bonus: fun(int) -&gt; int = n -&gt; n + amount
    _ = bonus(10)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:30: ошибка: лямбда с захватом amount допустима только как непосредственный аргумент функции
        bonus: fun(int) -&gt; int = n -&gt; n + amount
                                 ^</pre></div>
</div></details>

<details><summary>лямбду с захватом можно только вызвать здесь, без сохранения или передачи дальше <span>— e429_arrow_capture_escape.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun store(f: fun(int) -&gt; int) -&gt; fun(int) -&gt; int {
    return f
}

fun main() {
    amount := 5
    _ = store(n -&gt; n + amount)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:12: ошибка: лямбду с захватом можно только вызвать здесь, без сохранения или передачи дальше
        return f
               ^
пример.k:2:12: ошибка: нужен fun(int) -&gt; int, а здесь fun(int, &amp;int) -&gt; int
        return f
               ^</pre></div>
</div></details>

<details><summary>лямбда: нужно параметров 1, а здесь 2 <span>— e430_arrow_arity.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    f: fun(int) -&gt; int = (a, b) -&gt; a + b
    _ = f(1)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:26: ошибка: лямбда: нужно параметров 1, а здесь 2
        f: fun(int) -&gt; int = (a, b) -&gt; a + b
                             ^</pre></div>
</div></details>

<details><summary>p нельзя менять: p — параметр только для чтения (p: *Player — чтобы менять) <span>— e431_ufcs_view.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:10:5: ошибка: p нельзя менять: p — параметр только для чтения (p: *Player — чтобы менять)
        p.play()
        ^</pre></div>
</div></details>

<details><summary>add меняет player, а этот аргумент смотрит на player — то же значение (его могут освободить, пока его читают); передайте копию: .clone() <span>— e432_ufcs_alias.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:17: ошибка: add меняет player, а этот аргумент смотрит на player — то же значение (его могут освободить, пока его читают); передайте копию: .clone()
        player.add(&amp;player)
                    ^
пример.k:12:17: ошибка: player.add меняет player.score, а этот аргумент смотрит на player — то же значение (его могут освободить, пока его читают); передайте копию: .clone()
        player.add(&amp;player)
                    ^</pre></div>
</div></details>

<details><summary>total нельзя менять: total — параметр только для чтения (total: *int — чтобы менять) <span>— e433_arrow_mut_capture.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    items: list[int] = {1, 2}
    total := 0
    items.each(x -&gt; total += x)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:21: ошибка: total нельзя менять: total — параметр только для чтения (total: *int — чтобы менять)
        items.each(x -&gt; total += x)
                        ^</pre></div>
</div></details>

<details><summary>лямбда должна вернуть значение для вывода типа результата <span>— e434_arrow_infer_no_return.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    items: list[int] = {1, 2}
    _ = items.map(x -&gt; {})
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:19: ошибка: лямбда должна вернуть значение для вывода типа результата
        _ = items.map(x -&gt; {})
                      ^</pre></div>
</div></details>

<details><summary>read может ждать внутри lock (операция .recv() в receive). Выйдите из lock перед вызовом <span>— e435_callback_lock_wait.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:18: ошибка: read может ждать внутри lock (операция .recv() в receive). Выйдите из lock перед вызовом
            m += read(ch) or 0
                     ^</pre></div>
</div></details>

<details><summary>edit может ждать внутри lock (операция .recv() в -&gt;). Выйдите из lock перед вызовом <span>— e436_db_wait.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>std:db.k:654:13: ошибка: edit может ждать внутри lock (операция .recv() в -&gt;). Выйдите из lock перед вызовом
            edit(*row)
                ^</pre></div>
</div></details>

<details><summary>body может ждать внутри lock (операция time.sleep в sleep). Выйдите из lock перед вызовом <span>— e437_db_sleep.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>std:db.k:746:23: ошибка: body может ждать внутри lock (операция time.sleep в sleep). Выйдите из lock перед вызовом
            result := body(&amp;tx)
                          ^</pre></div>
</div></details>

<details><summary>«*» передаёт доступ для изменения только в *-параметр: f(*x) <span>— e438_generic_view_amp.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Player {
    name: string
}

fun inspect[T](row: &amp;T) {}

fun main() {
    p := Player{name: "Катя"}
    inspect(*p)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:13: ошибка: «*» передаёт доступ для изменения только в *-параметр: f(*x)
        inspect(*p)
                ^</pre></div>
</div></details>

<details><summary>«*» передаёт доступ для изменения только в *-параметр: f(*x) <span>— e439_overload_own_amp.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun score(n: int) -&gt; int = n

fun score(name: string) -&gt; int = name.len

fun main() {
    points := 7
    _ = score(*points)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:7:15: ошибка: «*» передаёт доступ для изменения только в *-параметр: f(*x)
        _ = score(*points)
                  ^</pre></div>
</div></details>

<details><summary>p нельзя менять: p заимствован через &amp;, его можно только читать; самостоятельное значение — .clone() <span>— e440_lock_view_mutate.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:12:9: ошибка: p нельзя менять: p заимствован через &amp;, его можно только читать; самостоятельное значение — .clone()
            p.spend()
            ^</pre></div>
</div></details>

<details><summary>player.names нельзя менять: player заимствован через &amp;, его можно только читать; самостоятельное значение — .clone() <span>— e441_lock_view_take.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Player {
    names: list[string]
}

fun main() {
    player := mutex[Player]({})
    lock &amp;player {
        _ = player.names.take()
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:20: ошибка: player.names нельзя менять: player заимствован через &amp;, его можно только читать; самостоятельное значение — .clone()
            _ = player.names.take()
                       ^</pre></div>
</div></details>

<details><summary>n нельзя менять: n заимствован через &amp;, его можно только читать; самостоятельное значение — .clone() <span>— e442_lock_view_alias.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun set(x: *int) {
    x = 1
}

fun main() {
    m := mutex[int](0)
    lock n := &amp;m {
        set(*n)
    }
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:14: ошибка: n нельзя менять: n заимствован через &amp;, его можно только читать; самостоятельное значение — .clone()
            set(*n)
                 ^</pre></div>
</div></details>

<details><summary>pair: chan[bool] — не chan[T] (параметр right) <span>— e443_channel_generic_mismatch.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun pair[T](left: &amp;chan[T], right: &amp;chan[T]) {}

fun main() {
    a := chan[int](1)
    b := chan[bool](1)
    pair(a, b)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:6:13: ошибка: pair: chan[bool] — не chan[T] (параметр right)
        pair(a, b)
                ^</pre></div>
</div></details>

<details><summary>циклический псевдоним типа First <span>— e446_alias_cycle.k</span></summary><div class="inner">
<div class="code"><pre class="k">type First = Second
type Second = First

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:6: ошибка: циклический псевдоним типа First
    type First = Second
         ^</pre></div>
</div></details>

<details><summary>std:db: правая часть сравнения не должна зависеть от строки <span>— e447_db_row_dependency.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:46: ошибка: std:db: правая часть сравнения не должна зависеть от строки
            .where(p -&gt; p.id == 1 || p.score &gt; p.id)
                                                 ^</pre></div>
</div></details>

<details><summary>condition: &amp;string — не V (параметр value) <span>— e448_db_predicate_type.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:45: ошибка: condition: &amp;string — не V (параметр value)
            .where(p -&gt; p.id == 1 || p.score == "unsafe")
                                                ^
пример.k:15:42: ошибка: нужен db.Condition, а здесь int
            .where(p -&gt; p.id == 1 || p.score == "unsafe")
                                             ^</pre></div>
</div></details>

<details><summary>в std нет sqlite (есть fmt, temp, thread, task, build, json, embed, runtime_task, args, binary, cbor, compute, crypto, csv, datetime, db, dbadmin, glob, heap, http, iter, jsonstream, markdown, math, net, os, process, rand, reflect, regex, rpc, sort, strings, tar, time, serverops, appclient, url, ws, xml, xz, zip) <span>— e449_removed_sql.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:sqlite"
import "std:pg"

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:1:1: ошибка: в std нет sqlite (есть fmt, temp, thread, task, build, json, embed, runtime_task, args, binary, cbor, compute, crypto, csv, datetime, db, dbadmin, glob, heap, http, iter, jsonstream, markdown, math, net, os, process, rand, reflect, regex, rpc, sort, strings, tar, time, serverops, appclient, url, ws, xml, xz, zip)
    import "std:sqlite"
    ^
пример.k:2:1: ошибка: в std нет pg (есть fmt, temp, thread, task, build, json, embed, runtime_task, args, binary, cbor, compute, crypto, csv, datetime, db, dbadmin, glob, heap, http, iter, jsonstream, markdown, math, net, os, process, rand, reflect, regex, rpc, sort, strings, tar, time, serverops, appclient, url, ws, xml, xz, zip)
    import "std:pg"
    ^</pre></div>
</div></details>

<details><summary>{x:.2} — знаков после точки — у дробных, а здесь list[int] <span>— e450_print_spec.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    items: list[int] = {1, 2, 3}
    fmt.println("{items:.2} {items:x}")
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:19: ошибка: {x:.2} — знаков после точки — у дробных, а здесь list[int]
        fmt.println("{items:.2} {items:x}")
                      ^
пример.k:5:30: ошибка: {x:x} — у целых, а здесь list[int]
        fmt.println("{items:.2} {items:x}")
                                 ^</pre></div>
</div></details>

<details><summary>retain(...).each меняет xp, а этот аргумент смотрит на xp — то же значение (его могут освободить, пока его читают); передайте копию: .clone() <span>— e451_retain_alias.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xp: list[int] = {5, 10, 20}
    xp
        .retain(p -&gt; p &gt;= xp[0])
        .each(p -&gt; p *= 2)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:17: ошибка: retain(...).each меняет xp, а этот аргумент смотрит на xp — то же значение (его могут освободить, пока его читают); передайте копию: .clone()
            .retain(p -&gt; p &gt;= xp[0])
                    ^
пример.k:4:17: ошибка: xp.each меняет xp, а этот аргумент смотрит на xp — то же значение (его могут освободить, пока его читают); передайте копию: .clone()
            .retain(p -&gt; p &gt;= xp[0])
                    ^</pre></div>
</div></details>

<details><summary>via меняет длину xs (cut (retain), пример.k:8), а это часть чужого списка: её длина — не своя; дайте весь список или копию — .clone() <span>— e452_retain_slice.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:13:12: ошибка: via меняет длину xs (cut (retain), пример.k:8), а это часть чужого списка: её длина — не своя; дайте весь список или копию — .clone()
        via(*xs[1..])
               ^</pre></div>
</div></details>

<details><summary>xs нельзя менять: xs — параметр только для чтения (xs: *list[int] — чтобы менять) <span>— e453_retain_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun cut(xs: &amp;list[int]) {
    xs
        .retain(p -&gt; p &gt; 0)
}

fun main() {}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:2:5: ошибка: xs нельзя менять: xs — параметр только для чтения (xs: *list[int] — чтобы менять)
        xs
        ^</pre></div>
</div></details>

<details><summary>нужен bool, а здесь int <span>— e454_retain_test.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {1, 2, 3}
    xs
        .retain(p -&gt; p + 1)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:4:24: ошибка: нужен bool, а здесь int
            .retain(p -&gt; p + 1)
                           ^</pre></div>
</div></details>

<details><summary>teams меняется, а аргумент teams[...].scores (строка 17) смотрит на неё и используется дальше (строка 19); возьмите копию: аргумент teams[...].scores := teams[...].scores.clone(), или закончите с аргумент teams[...].scores раньше <span>— e455_retain_factory.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:19:21: ошибка: teams меняется, а аргумент teams[...].scores (строка 17) смотрит на неё и используется дальше (строка 19); возьмите копию: аргумент teams[...].scores := teams[...].scores.clone(), или закончите с аргумент teams[...].scores раньше
            .each(action())
                        ^</pre></div>
</div></details>

<details><summary>xp меняется, а original (строка 3) смотрит на неё и используется дальше (строка 6); возьмите копию: original := xp.clone(), или закончите с original раньше <span>— e456_retain_live_view.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xp: list[int] = {5, 10, 20}
    original := &amp;xp
    xp
        .retain(p -&gt; p &gt;= 10)
    assert(original.len &gt; 0)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:16: ошибка: xp меняется, а original (строка 3) смотрит на неё и используется дальше (строка 6); возьмите копию: original := xp.clone(), или закончите с original раньше
            .retain(p -&gt; p &gt;= 10)
                   ^</pre></div>
</div></details>

<details><summary>scores.each меняет scores, а этот аргумент смотрит на scores — то же значение (его могут освободить, пока его читают); передайте копию: .clone() <span>— e457_retain_callback.k</span></summary><div class="inner">
<div class="code"><pre class="k">scores: list[int] = {1, 2, 3}

fun reset(p: *int) {
    scores.clear()
}

fun main() {
    scores
        .retain(p -&gt; p &gt; 0)
        .each(reset)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:8:5: ошибка: scores.each меняет scores, а этот аргумент смотрит на scores — то же значение (его могут освободить, пока его читают); передайте копию: .clone()
        scores
        ^</pre></div>
</div></details>

<details><summary>map создаёт новый список. Сохраните результат через x := xp.where(...).map(...). Для изменения исходного списка есть retain(...).each(...). <span>— e458_retain_hint.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xp: list[int] = {5, 10, 20}
    xp
        .where(p -&gt; p &gt;= 10)
        .map(p -&gt; p * 2)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:13: ошибка: map создаёт новый список. Сохраните результат через x := xp.where(...).map(...). Для изменения исходного списка есть retain(...).each(...).
            .map(p -&gt; p * 2)
                ^</pre></div>
</div></details>

<details><summary>packet уже забран в предыдущем аргументе finish(...) (строка 11), вычислите нужное значение до вызова <span>— e459_generic_owned_order.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Packet {
    data: string
}

fun length(packet: &amp;Packet) -&gt; int = packet.data.len

fun finish[T](packet: Packet, value: &amp;T) {}

fun main() {
    packet := Packet{data: "abc"}
    finish(packet, length(&amp;packet))
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:11:28: ошибка: packet уже забран в предыдущем аргументе finish(...) (строка 11), вычислите нужное значение до вызова
        finish(packet, length(&amp;packet))
                               ^</pre></div>
</div></details>

<details><summary>packet уже забран в предыдущем аргументе finish(...) (строка 9), вычислите нужное значение до вызова <span>— e460_generic_owned_ufcs.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Packet {
    data: string
}

fun finish[T](packet: T, value: int) {}

fun main() {
    packet := Packet{data: "abc"}
    packet.finish(packet.data.len)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:9:19: ошибка: packet уже забран в предыдущем аргументе finish(...) (строка 9), вычислите нужное значение до вызова
        packet.finish(packet.data.len)
                      ^</pre></div>
</div></details>

<details><summary>items уже забран в предыдущем аргументе submit(...) (строка 5), вычислите нужное значение до вызова <span>— e461_generic_owned_named.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun submit[T](count: int, data: T) {}

fun main() {
    items: list[int] = {4, 5, 6}
    submit(data: items, count: items.len)
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:5:32: ошибка: items уже забран в предыдущем аргументе submit(...) (строка 5), вычислите нужное значение до вызова
        submit(data: items, count: items.len)
                                   ^</pre></div>
</div></details>

<details><summary>std:db: Row.data — нужен int, string, bool, f64 или db.Blob <span>— e462_db_fake_blob.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:17:27: ошибка: std:db: Row.data — нужен int, string, bool, f64 или db.Blob
        archive: Archive = db.open(db.Config{storage: db.Storage.Memory})?
                              ^
пример.k:18:25: ошибка: std:db: Row.data — нужен int, string, bool, f64 или db.Blob
        return archive.close()
                            ^
пример.k:17:27: ошибка: open[S = Archive]: std:db: Row.data — нужен int, string, bool, f64 или db.Blob
        archive: Archive = db.open(db.Config{storage: db.Storage.Memory})?
                              ^
  там: std:db.k:338:5
        attach(*game, &amp;link, true)?
        ^
пример.k:18:25: ошибка: close[S = Archive]: std:db: Row.data — нужен int, string, bool, f64 или db.Blob
        return archive.close()
                            ^
  там: std:db.k:359:13
        link := source(game)?
                ^</pre></div>
</div></details>

<details><summary>нужен db.Column[Row, string], а здесь db.Column[Row, db.Blob] <span>— e463_db_blob_text.k</span></summary><div class="inner">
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
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:15:23: ошибка: нужен db.Column[Row, string], а здесь db.Column[Row, db.Blob]
            .where(f -&gt; f.data == "text")
                          ^</pre></div>
</div></details>

<details><summary>эта операция — для целых, а здесь f64 <span>— e464_float_update.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    x := 5.5
    x %= 2.0
    x &amp;= 2.0
    x |= 2.0
    x ^= 2.0
    x = x % 2.0
}</pre></div>
<div class="box err"><div class="h">Ошибка компиляции</div><pre>пример.k:3:5: ошибка: эта операция — для целых, а здесь f64
        x %= 2.0
        ^
пример.k:4:5: ошибка: эта операция — для целых, а здесь f64
        x &amp;= 2.0
        ^
пример.k:5:5: ошибка: эта операция — для целых, а здесь f64
        x |= 2.0
        ^
пример.k:6:5: ошибка: эта операция — для целых, а здесь f64
        x ^= 2.0
        ^
пример.k:7:11: ошибка: эта операция — для целых, а здесь f64
        x = x % 2.0
              ^</pre></div>
</div></details>

</div>
