## Panics

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#panic-ref) · [All chapters](../../doc.md)

A panic stops the program at runtime and reports the cause and location. These examples preserve the runtime's exact messages. The compiler language setting controls compiler diagnostics and leaves the text emitted by a running program unchanged.

<div class="err-list">
<details><summary>Index 3 is out of bounds for a list of length 1 <span>— p01_index_panic.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {}
    xs.push(1)
    i := 3
    xs[i] = 5
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:5:7: индекс 3 за пределами (длина 1)
стек (последний вызов — сверху):
  main — example.k:5</pre></div>
</div></details>
<details><summary>The main function returned an error because drawing.kntr was missing <span>— p02_main_error.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun open(path: &amp;string) -&gt; string or string {
    return fail "file {path} not found"
}

fun main() -&gt; void or string {
    text := open("drawing.kntr")?
    fmt.println(text)
    return ok
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>ошибка: file drawing.kntr not found</pre></div>
</div></details>
<details><summary>Division by zero <span>— p03_div_zero.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun avg(sum: int, n: int) -&gt; int {
    return sum / n
}

fun main() {
    xs: list[int] = {}
    fmt.print("{}\n", avg(10, 2))
    fmt.print("{}\n", avg(10, xs.len))
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:16: деление на ноль
стек (последний вызов — сверху):
  avg — example.k:4
  main — example.k:10</pre></div>
</div></details>
<details><summary>Slice [1..5] exceeds a string of length 3 <span>— p04_slice_range.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    s: string = "abc"
    n := 5
    fmt.println("{s[1..n]}")
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:6:20: часть [1..5] вне строки (len 3)
стек (последний вызов — сверху):
  main — example.k:10</pre></div>
</div></details>
<details><summary>Channel receive cannot proceed without a sender <span>— p05_chan_nobody.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    ch := chan[int](4)
    x := ch.recv() or -1
    fmt.println("{x}")
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:5:17: ждать некого: ни одна задача и ни один поток не работают, а канал пуст (или полон) — так будет всегда
стек (последний вызов — сверху):
  kr_wait_thread_run — std:runtime_task.k:2681
  kr_wait_thread — std:runtime_task.k:2776
  kr_select_blocking — std:runtime_task.k:2386
  kr_select — std:runtime_task.k:2410
  kr_chan_recv — std:runtime_task.k:2443
  main — example.k:5</pre></div>
</div></details>
<details><summary>Sending to a closed channel <span>— p06_send_closed.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    ch := chan[int](4)
    ch.close()
    ch.send(1)
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:12: send в закрытый канал
стек (последний вызов — сверху):
  kr_select_try — std:runtime_task.k:2032
  kr_select_blocking — std:runtime_task.k:2341
  kr_select — std:runtime_task.k:2410
  kr_chan_send — std:runtime_task.k:2428
  main — example.k:4</pre></div>
</div></details>
<details><summary>No task can make a select case ready <span>— p07_select_nobody.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    a := chan[int](1)
    b := chan[int](1)
    select {
    case x := a.recv():
        fmt.println("a")
    case y := b.recv():
        fmt.println("b")
    }
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:6:5: ждать некого: ни одна задача и ни один поток не работают, а канал пуст (или полон) — так будет всегда
стек (последний вызов — сверху):
  kr_wait_thread_run — std:runtime_task.k:2681
  kr_wait_thread — std:runtime_task.k:2776
  kr_select_blocking — std:runtime_task.k:2386
  kr_select — std:runtime_task.k:2410
  main — example.k:13</pre></div>
</div></details>
<details><summary>The map has no key “b”. Check with has or get <span>— p08_map_missing.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[string, int] = {}
    m["a"] = 1
    x := m["b"]
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:11: нет ключа «b» (m.has(k), m.get(k) — проверить)
стек (последний вызов — сверху):
  main — example.k:4</pre></div>
</div></details>
<details><summary>Index 2 is out of bounds after clearing the list <span>— p09_index_after_clear.k</span></summary><div class="inner">
<p>The loop changes xs.len, so the index check must stay.</p>
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {}
    for i in 0..5 {
        xs.push(i)
    }
    s := 0
    for i in 0..xs.len {
        if i == 2 {
            xs.clear()
        }
        s += xs[i]
    }
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:11:16: индекс 2 за пределами (длина 0)
стек (последний вызов — сверху):
  main — example.k:11</pre></div>
</div></details>
<details><summary>2147483647 + 1 overflows i32 <span>— p10_overflow.k</span></summary><div class="inner">
<p>Signed overflow panics under kontur run and in tests, a build without --debug wraps instead.</p>
<div class="code"><pre class="k">fun main() {
    n: i32 = 2147483647
    k: i32 = 1
    m := n + k
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:12: переполнение: 2147483647 + 1 не помещается в i32
стек (последний вызов — сверху):
  main — example.k:4</pre></div>
</div></details>
<details><summary>The pool entry has been removed <span>— p11_pool_stale_handle.k</span></summary><div class="inner">
<p>Reading a removed pool handle panics, even when another entry has reused its slot.</p>
<div class="code"><pre class="k">struct E {
    hp: int
}

fun main() {
    p: pool[E] = {}
    h := p.add({hp: 1})
    p.remove(h)
    p.add({hp: 2})
    p[h].hp = 5
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:10:6: по этой ручке элемента нет (удалён — или ручка другого pool): p.has(h) или if &amp;e := p.get(h) — проверить
стек (последний вызов — сверху):
  main — example.k:10</pre></div>
</div></details>
<details><summary>All tasks are blocked on channels <span>— p12_tasks_wait_each_other.k</span></summary><div class="inner">
<p>All tasks are waiting on channels and no sender can make progress. The runtime reports a deadlock.</p>
<div class="box note"><div class="h">Native environment</div><pre>Requires the native scheduler to detect a task deadlock. The single-stack sandbox cannot resume these tasks.</pre></div>
<div class="code"><pre class="k">fun wait_for(ch: &amp;chan[int]) {
    _ = ch.recv()
}

fun main() {
    a := chan[int](1)
    b := chan[int](1)
    task wait_for(a.clone())
    task wait_for(b.clone())
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: task: задачи ждут друг друга: все стоят на каналах, а послать или забрать некому (так будет всегда)
стек (последний вызов — сверху):
  kr_task_wait_all — std:runtime_task.k:577</pre></div>
</div></details>
<details><summary>A group is waiting on work that cannot finish <span>— p14_group_deadlock.k</span></summary><div class="inner">
<p>The main task waits for the group while the group waits for main to drain a two-slot channel. The runtime reports a deadlock even if the workers stop after main does.</p>
<div class="box note"><div class="h">Native environment</div><pre>Requires native execution. The test excludes web targets.</pre></div>
<div class="code"><pre class="k">fun send_one(out: &amp;chan[int]) {
    out.send(1)
}

fun main() {
    out := chan[int](2)
    group {
        for i in 0..10 {
            task send_one(&amp;out)
        }
    }
    _ = out.recv()
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:7:5: ждать некого: все задачи стоят на каналах, ни один поток не работает — так будет всегда
стек (последний вызов — сверху):
  runtime_task.kr_wait_stalled — std:runtime_task.k:2675
  kr_wait_thread_run — std:runtime_task.k:2750
  kr_wait_thread — std:runtime_task.k:2776
  kr_select_blocking — std:runtime_task.k:2386
  kr_select — std:runtime_task.k:2410
  kr_chan_recv — std:runtime_task.k:2443
  kr_group_receive_firm — std:runtime_task.k:2645
  main — example.k:17</pre></div>
</div></details>
<details><summary>Reading an empty box <span>— p15_box_empty.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

import "std:fmt"

struct Node {
    v: int,
    next: box[Node]
}

fun main() {
    n: Node = {v: 1}
    fmt.println("{n.next.v}")
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:12:21: box пуст: в нём ещё ничего не лежит (b = box(...))
стек (последний вызов — сверху):
  main — example.k:13</pre></div>
</div></details>
<details><summary>Calling an uninitialized function value <span>— p16_proc_empty.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

struct Button {
    text: string,
    on_click: fun()
}

fun main() {
    b: Button = {text: "nothing"}
    b.on_click()
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:10:15: в процедуре-значении ничего нет: ей не дали процедуру (f = имя или fun(...) { })
стек (последний вызов — сверху):
  main — example.k:10</pre></div>
</div></details>
<details><summary>Index 3 is out of bounds for an array of length 3 <span>— p17_array_2d_index.k</span></summary><div class="inner">
<p>The second index is checked just like the first.</p>
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    g: int[2][3] = {}
    j := 3
    fmt.println("{g[1][j]}")
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:6:23: индекс 3 за пределами (длина 3)
стек (последний вызов — сверху):
  main — example.k:7</pre></div>
</div></details>
<details><summary>Waiting on a channel while holding a lock <span>— p18_wait_in_lock.k</span></summary><div class="inner">
<p>The function arrives over a channel, beyond the compiler's local value flow.</p>
<div class="code"><pre class="k">fun receive(ch: chan[int]) -&gt; int? = ch.recv()

fun call_with_lock(read: fun(chan[int]) -&gt; int?, ch: chan[int]) {
    m := mutex[int](0)
    lock *m {
        v := read(ch) or 0
        m += v
    }
}

fun main() {
    ch := chan[int](1)
    readers := chan[fun(chan[int]) -&gt; int?](1)
    readers.send(receive)
    if read := readers.recv() {
        call_with_lock(read, ch)
    }
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:1:45: ждать канал внутри lock нельзя: пока ждут, mutex стоит закрытым (и задача может продолжить на другом потоке) — выйдите из lock, потом ждите
стек (последний вызов — сверху):
  kr_select_blocking — std:runtime_task.k:2354
  kr_select — std:runtime_task.k:2410
  kr_chan_recv — std:runtime_task.k:2443
  receive — example.k:1
  call_with_lock — example.k:6
  main — example.k:16</pre></div>
</div></details>
<details><summary>Locking the same mutex twice <span>— p19_lock_in_lock.k</span></summary><div class="inner">
<p>Locking the same mutex twice would make the current task wait on itself.</p>
<div class="code"><pre class="k">fun main() {
    m := mutex[int](0)
    m2 := m.clone()
    lock *m {
        lock v := *m2 {
            v += 1
        }
    }
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:5:23: lock внутри lock того же mutex: он ждал бы сам себя
стек (последний вызов — сверху):
  kr_mutex_enter — std:runtime_task.k:2922
  main — example.k:7</pre></div>
</div></details>
<details><summary>Collecting a task result twice <span>— p20_wait_twice.k</span></summary><div class="inner">
<p>Collect a task result only once.</p>
<div class="code"><pre class="k">import "std:fmt"

fun sq(x: int) -&gt; int {
    return x * x
}

fun main() {
    h := task sq(3)
    fmt.println("{h.wait()}")
    fmt.println("{h.wait()}")
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:10:25: задачи нет: её уже дождались (wait — один раз) или не запускали
стек (последний вызов — сверху):
  main — example.k:10</pre></div>
</div></details>
<details><summary>Slice [1..5] exceeds a list of length 3 <span>— p21_slice_bounds.k</span></summary><div class="inner">
<p>The runtime checks slice bounds.</p>
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    xs: list[int] = {1, 2, 3}
    i := 5
    p := xs[1..i]
    fmt.println("{p.len}")
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:6:12: часть [1..5] вне списка (len 3)
стек (последний вызов — сверху):
  main — example.k:9</pre></div>
</div></details>
<details><summary>Negative index after an incomplete bounds check <span>— p22_index_after_check.k</span></summary><div class="inner">
<p>The condition i &lt; xs.len does not prove i &gt;= 0. The check stays.</p>
<div class="code"><pre class="k">import "std:fmt"

fun at(xs: &amp;list[int], i: int) -&gt; int {
    if i &lt; xs.len {
        return xs[i]
    }
    return 0
}

fun main() {
    xs: list[int] = {1, 2, 3}
    fmt.println("{at(&amp;xs, -1)}")
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:5:18: индекс -1 за пределами (длина 3)
стек (последний вызов — сверху):
  at — example.k:5
  main — example.k:12</pre></div>
</div></details>
<details><summary>Division by zero in a task <span>— p23_task_result_panic.k</span></summary><div class="inner">
<p>A panic inside a task terminates the process at the error site.</p>
<div class="code"><pre class="k">import "std:fmt"

fun count(n: int) -&gt; int {
    return 10 / n
}

fun main() {
    h := task count(0)
    fmt.println("{h.wait()}")
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:15: деление на ноль
стек (последний вызов — сверху):
  count — example.k:4
  kr_life_main — std:runtime_task.k:1400</pre></div>
</div></details>
<details><summary>Index 7 is out of bounds. The panic handler runs before exit <span>— p24_on_panic.k</span></summary><div class="inner">
<p>Use on_panic for a short diagnostic before the process stops.</p>
<div class="code"><pre class="k">import "std:fmt"

fun on_panic(message: &amp;string) {
    fmt.println("saved before exit: {message}")
}

fun main() {
    nums: list[int] = {1, 2, 3}
    i := 7
    fmt.println("{nums[i]}")
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:10:23: индекс 7 за пределами (длина 3)
стек (последний вызов — сверху):
  main — example.k:11</pre></div>
</div></details>
<details><summary>Removing an element at index 5 from a list of length 2 <span>— p25_remove_out_of_range.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {1, 2}
    _ = xs.remove(5)
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:3:18: индекс 5 за пределами (длина 2)
стек (последний вызов — сверху):
  main — example.k:3</pre></div>
</div></details>
<details><summary>7 is outside the valid range of Dir <span>— p26_enum_out_of_range.k</span></summary><div class="inner">
<div class="code"><pre class="k">enum Dir {
    Up
    Down
}

fun main() {
    n := 7
    d := Dir(n)
    _ = d
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:8:13: в Dir нет значения 7: их 2, от 0 до 1
стек (последний вызов — сверху):
  main — example.k:8</pre></div>
</div></details>
<details><summary>The handle belongs to another pool <span>— p27_pool_foreign_handle.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Enemy {
    hp: int
}

fun main() {
    a: pool[Enemy] = {}
    b: pool[Enemy] = {}
    h := a.add({hp: 1})
    _ = b.add({hp: 2})
    b[h].hp = 5
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:10:6: по этой ручке элемента нет (удалён — или ручка другого pool): p.has(h) или if &amp;e := p.get(h) — проверить
стек (последний вызов — сверху):
  main — example.k:10</pre></div>
</div></details>
<details><summary>Closing a channel twice <span>— p28_chan_close_twice.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    c := chan[int](1)
    c.close()
    c.close()
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:12: close у закрытого канала: закрывает один — тот, кто шлёт
стек (последний вызов — сверху):
  main — example.k:4</pre></div>
</div></details>
<details><summary>300 does not fit in u8 <span>— p29_narrow_conversion.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    n := 300
    b := u8(n)
    _ = b
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:3:12: 300 не помещается в u8 (по кругу, нарочно, — x as u8)
стек (последний вызов — сверху):
  main — example.k:3</pre></div>
</div></details>
<details><summary>The slice ends in the middle of a UTF-8 character <span>— p30_slice_mid_letter.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    s := "Пуск"
    fmt.println(s[0..1])
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:5:18: часть [0..1] режет букву посередине (байт 1 — внутри буквы UTF-8): по буквам — for i, c in s; байты как есть — в unsafe { }
стек (последний вызов — сверху):
  main — example.k:9</pre></div>
</div></details>
<details><summary>Format has no variant with value 5 <span>— p31_enum_value.k</span></summary><div class="inner">
<div class="code"><pre class="k">enum Format u32 {
    RGBA8 = 37
    BGRA8 = 44
}

fun main() {
    n := 5
    f := Format(n)
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:8:16: в Format нет значения с числом 5
стек (последний вызов — сверху):
  main — example.k:8</pre></div>
</div></details>
<details><summary>Missing Shape <span>— p32_union_switch_nil.k</span></summary><div class="inner">
<div class="code"><pre class="k">struct Circle {
    r: f32
}

struct Rect {
    w: f32
}

union Shape {
    Circle
    Rect
}

fun area(s: &amp;Shape) -&gt; f32 {
    switch v in s {
    case Circle:
        return v.r
    case Rect:
        return v.w
    }
}

fun main() {
    empty: Shape? = none
    if value := empty {
        _ = area(value)
    } else {
        panic("missing Shape")
    }
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:28:14: missing Shape
стек (последний вызов — сверху):
  main — example.k:28</pre></div>
</div></details>
<details><summary>Dividing the minimum signed integer by −1 overflows <span>— p33_divmin.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := -9223372036854775807 - 1
    b := -1
    _ = a / b
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:11: переполнение при делении MIN / -1
стек (последний вызов — сверху):
  main — example.k:4</pre></div>
</div></details>
<details><summary>Dividing the minimum i8 by −1 overflows <span>— p33_divmin8.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := i8(-128)
    b := i8(-1)
    _ = a / b
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:11: переполнение при делении MIN / -1
стек (последний вызов — сверху):
  main — example.k:4</pre></div>
</div></details>
<details><summary>Shift count outside the range of a 32-bit value <span>— p33_shift32.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := u32(1)
    n := 40
    _ = a &lt;&lt; n
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:11: сдвиг: число разрядов вне диапазона
стек (последний вызов — сверху):
  main — example.k:4</pre></div>
</div></details>
<details><summary>Shift count outside the range of a 64-bit value <span>— p33_shift64.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := 1
    n := 64
    _ = a &lt;&lt; n
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:11: сдвиг: число разрядов вне диапазона
стек (последний вызов — сверху):
  main — example.k:4</pre></div>
</div></details>
<details><summary>Shift assignment with an invalid count <span>— p33_shift_assign.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    value := u32(1)
    count := 40
    value &lt;&lt;= count
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:5: сдвиг: число разрядов вне диапазона
стек (последний вызов — сверху):
  main — example.k:4</pre></div>
</div></details>
<details><summary>A negative shift count <span>— p33_shiftnegative.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := 1
    n := -1
    _ = a &lt;&lt; n
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:11: сдвиг: число разрядов вне диапазона
стек (последний вызов — сверху):
  main — example.k:4</pre></div>
</div></details>
<details><summary>Right shift with an invalid count <span>— p33_shiftright.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := 1
    n := 64
    _ = a &gt;&gt; n
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:11: сдвиг: число разрядов вне диапазона
стек (последний вызов — сверху):
  main — example.k:4</pre></div>
</div></details>
<details><summary>Invalid raw JSON. Validate external fragments with json.decode <span>— p34_json_raw_invalid.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:json"

fun main() {
    value: json.Raw = {text: "[1,]"}
    _ = json.encode(value)
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: json.Raw: неверный JSON-фрагмент; сначала проверьте его через json.decode
стек (последний вызов — сверху):
  main — example.k:5</pre></div>
</div></details>
<details><summary>Negative map capacity <span>— p35_map_reserve_negative.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, int] = {}
    m.reserve(-1)
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:3:14: reserve(n): map capacity does not fit
стек (последний вызов — сверху):
  main — example.k:3</pre></div>
</div></details>
<details><summary>Map capacity overflow <span>— p36_map_reserve_overflow.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, int] = {}
    m.reserve(9223372036854775807)
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:3:14: reserve(n): map capacity does not fit
стек (последний вызов — сверху):
  main — example.k:3</pre></div>
</div></details>
<details><summary>Negative string capacity <span>— p36_string_reserve_negative.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    text: string = {}
    text.reserve(-1)
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: string.reserve: неверная ёмкость строки
стек (последний вызов — сверху):
  main — example.k:3</pre></div>
</div></details>
<details><summary>Index 0 is out of bounds after the receiver changes <span>— p36_string_reserve_receiver_replaced.k</span></summary><div class="inner">
<div class="code"><pre class="k">names: list[string] = {}

fun erase() -&gt; int {
    names = {}
    return 64
}

fun main() {
    names.push("a")
    names[0].reserve(erase())
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:10:10: индекс 0 за пределами (длина 0)
стек (последний вызов — сверху):
  main — example.k:10</pre></div>
</div></details>
<details><summary>The parallel loop range is too large <span>— p37_parallel_range_large.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    high: u64 = 18446744073709551615
    parallel for i in 0..=high {
        assert(false)
    }
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:3:23: parallel for: диапазон слишком велик
стек (последний вызов — сверху):
  main — example.k:6</pre></div>
</div></details>
<details><summary>The parallel sum overflows i64 <span>— p37_parallel_sum_overflow.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    sum: int = 9223372036854775807
    parallel for i in 0..1 {
        sum += 1
    }
    _ = sum
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:3:14: переполнение: 9223372036854775807 + 1 не помещается в i64
стек (последний вызов — сверху):
  main — example.k:8</pre></div>
</div></details>
<details><summary>The inclusive slice end is too large <span>— p37_slice_inclusive_max.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    text := "ab"
    hi: int = 9223372036854775807
    _ = text[0..=hi]
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:15: включительная граница среза слишком велика
стек (последний вызов — сверху):
  main — example.k:7</pre></div>
</div></details>
<details><summary>The unsigned slice end does not fit in int <span>— p37_slice_unsigned_end.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {1, 2}
    hi: u64 = 18446744073709551615
    part := &amp;xs[0..=hi]
    _ = part
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:21: граница среза вне диапазона int
стек (последний вызов — сверху):
  main — example.k:6</pre></div>
</div></details>
<details><summary>A panic in a task stops the program <span>— p37_task_panic_fatal.k</span></summary><div class="inner">
<p>A task panic ends the program before wait() can return a result.</p>
<div class="code"><pre class="k">import "std:fmt"

fun fail() -&gt; int or string {
    panic("fatal task")
}

fun on_panic(message: &amp;string) {
    fmt.println("hook")
}

fun main() -&gt; void or string {
    h := task fail()
    n := h.wait()?
    fmt.println("unreachable {n}")
    return ok
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:10: fatal task
стек (последний вызов — сверху):
  fail — example.k:4
  kr_life_main — std:runtime_task.k:1400</pre></div>
</div></details>
<details><summary>A reader tried to lock its own mutex again <span>— p38_reader_reentrant.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m := mutex[int](0)
    alias := m.clone()
    lock &amp;m {
        lock *alias {
            alias = m + 1
        }
    }
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:5:21: lock внутри lock того же mutex: он ждал бы сам себя
стек (последний вызов — сверху):
  kr_mutex_rw_enter — std:runtime_task.k:2971
  main — example.k:8</pre></div>
</div></details>
<details><summary>A resumed task panicked <span>— p38_step_panic_fatal.k</span></summary><div class="inner">
<p>A panic after a task resumes also terminates the process.</p>
<div class="code"><pre class="k">fun fail(ch: &amp;chan[int]) {
    n := ch.recv() or 0
    assert(n == 7)
    panic("fatal step")
}

fun main() {
    ch := chan[int](1)
    task fail(&amp;ch)
    ch.send(7)
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:4:10: fatal step
стек (последний вызов — сверху):
  sbody_k.fail — example.k:4
  stask_k.fail — example.k:11
  kr_life_enter — std:runtime_task.k:1412
  kr_task_run_on — std:runtime_task.k:516
  kr_task_worker — std:runtime_task.k:762</pre></div>
</div></details>
<details><summary>A parallel iteration failed at item 17 <span>— p39_private_row_failure.k</span></summary><div class="inner">
<div class="code"><pre class="k">calls: int

fun width(i: int) -&gt; int {
    return i == 0 ? 3 : 9223372036854775807
}

fun item(i: int) -&gt; int {
    calls += 1
    if i == 17 {
        assert(calls == 21)
        panic("item 17 failed")
    }
    return i
}

fun row(width: int) -&gt; list[int] {
    values: list[int]
    for i in 0..width {
        values.push(item(i))
    }
    return values
}

fun main() {
    rows: list[list[int]]
    for i in 0..2 {
        rows.push(row(width(i)))
    }
    total := 0
    for i in 0..rows.len {
        values := &amp;rows[i]
        for x in &amp;values {
            total += x
        }
    }
    assert(total == 0)
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:11:14: item 17 failed
стек (последний вызов — сверху):
  item — example.k:11
  row — example.k:19
  main — example.k:27</pre></div>
</div></details>
<details><summary>A writer tried to lock its own mutex again <span>— p39_writer_reentrant.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m := mutex[int](0)
    alias := m.clone()
    lock *m {
        lock &amp;alias {
            m = alias + 1
        }
    }
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:5:21: lock внутри lock того же mutex: он ждал бы сам себя
стек (последний вызов — сверху):
  kr_mutex_rw_enter — std:runtime_task.k:2971
  main — example.k:8</pre></div>
</div></details>
<details><summary>The requested channel capacity is too large <span>— p40_chan_capacity.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    ch := chan[int](9223372036854775807)
    ch.close()
}</pre></div>
<div class="box panic"><div class="h">Panic</div><pre>panic: example.k:2:11: слишком большая ёмкость канала
стек (последний вызов — сверху):
  kr_chan_new — std:runtime_task.k:1562
  main — example.k:2</pre></div>
</div></details>
</div>
