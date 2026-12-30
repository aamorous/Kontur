## Паники

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#panic-ref)

Паника — ошибка в программе во время работы: она останавливает программу и пишет, где и что. Ниже приведены примеры и сообщения при запуске.

<div class="err-list">
<details><summary>индекс 3 за пределами (длина 1) <span>— p01_index_panic.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {}
    xs.push(1)
    i := 3
    xs[i] = 5
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:5:7: индекс 3 за пределами (длина 1)
стек (последний вызов — сверху):
  main — пример.k:5</pre></div>
</div></details>

<details><summary>ошибка: файл схема.kntr не найден <span>— p02_main_error.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun open(path: &amp;string) -&gt; string or string {
    return fail "файл {path} не найден"
}

fun main() -&gt; void or string {
    text := open("схема.kntr")?
    fmt.println(text)
    return ok
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>ошибка: файл схема.kntr не найден</pre></div>
</div></details>

<details><summary>деление на ноль <span>— p03_div_zero.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun avg(sum: int, n: int) -&gt; int {
    return sum / n
}

fun main() {
    xs: list[int] = {}
    fmt.print("{}\n", avg(10, 2))
    fmt.print("{}\n", avg(10, xs.len))
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:16: деление на ноль
стек (последний вызов — сверху):
  avg — пример.k:4
  main — пример.k:10</pre></div>
</div></details>

<details><summary>часть [1..5] вне строки (len 3) <span>— p04_slice_range.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    s: string = "abc"
    n := 5
    fmt.println("{s[1..n]}")
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:6:20: часть [1..5] вне строки (len 3)
стек (последний вызов — сверху):
  main — пример.k:10</pre></div>
</div></details>

<details><summary>ждать некого: ни одна задача и ни один поток не работают, а канал пуст (или полон) — так будет всегда <span>— p05_chan_nobody.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    ch := chan[int](4)
    x := ch.recv() or -1
    fmt.println("{x}")
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:5:17: ждать некого: ни одна задача и ни один поток не работают, а канал пуст (или полон) — так будет всегда
стек (последний вызов — сверху):
  kr_wait_thread_run — std:runtime_task.k:2681
  kr_wait_thread — std:runtime_task.k:2776
  kr_select_blocking — std:runtime_task.k:2386
  kr_select — std:runtime_task.k:2410
  kr_chan_recv — std:runtime_task.k:2443
  main — пример.k:5</pre></div>
</div></details>

<details><summary>send в закрытый канал <span>— p06_send_closed.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    ch := chan[int](4)
    ch.close()
    ch.send(1)
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:12: send в закрытый канал
стек (последний вызов — сверху):
  kr_select_try — std:runtime_task.k:2032
  kr_select_blocking — std:runtime_task.k:2341
  kr_select — std:runtime_task.k:2410
  kr_chan_send — std:runtime_task.k:2428
  main — пример.k:4</pre></div>
</div></details>

<details><summary>ждать некого: ни одна задача и ни один поток не работают, а канал пуст (или полон) — так будет всегда <span>— p07_select_nobody.k</span></summary><div class="inner">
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
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:6:5: ждать некого: ни одна задача и ни один поток не работают, а канал пуст (или полон) — так будет всегда
стек (последний вызов — сверху):
  kr_wait_thread_run — std:runtime_task.k:2681
  kr_wait_thread — std:runtime_task.k:2776
  kr_select_blocking — std:runtime_task.k:2386
  kr_select — std:runtime_task.k:2410
  main — пример.k:13</pre></div>
</div></details>

<details><summary>нет ключа «b» (m.has(k), m.get(k) — проверить) <span>— p08_map_missing.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[string, int] = {}
    m["a"] = 1
    x := m["b"]
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:11: нет ключа «b» (m.has(k), m.get(k) — проверить)
стек (последний вызов — сверху):
  main — пример.k:4</pre></div>
</div></details>

<details><summary>индекс 2 за пределами (длина 0) <span>— p09_index_after_clear.k</span></summary><div class="inner">
<p>for i in 0..xs.len: xs меняет длину внутри цикла — проверка индекса остаётся</p>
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
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:11:16: индекс 2 за пределами (длина 0)
стек (последний вызов — сверху):
  main — пример.k:11</pre></div>
</div></details>

<details><summary>переполнение: 2147483647 + 1 не помещается в i32 <span>— p10_overflow.k</span></summary><div class="inner">
<p>Знаковое переполнение при тестах и в kontur run — паника (в сборке без --debug: заворачивается).</p>
<div class="code"><pre class="k">fun main() {
    n: i32 = 2147483647
    k: i32 = 1
    m := n + k
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:12: переполнение: 2147483647 + 1 не помещается в i32
стек (последний вызов — сверху):
  main — пример.k:4</pre></div>
</div></details>

<details><summary>по этой ручке элемента нет (удалён — или ручка другого pool): p.has(h) или if &amp;e := p.get(h) — проверить <span>— p11_pool_stale_handle.k</span></summary><div class="inner">
<p>p[h] по удалённой ручке — паника (а не чужой элемент на том же месте).</p>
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
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:10:6: по этой ручке элемента нет (удалён — или ручка другого pool): p.has(h) или if &amp;e := p.get(h) — проверить
стек (последний вызов — сверху):
  main — пример.k:10</pre></div>
</div></details>

<details><summary>задачи ждут друг друга: все стоят на каналах, а послать или забрать некому (так будет всегда) <span>— p12_tasks_wait_each_other.k</span></summary><div class="inner">
<p>Все задачи стоят на каналах, а послать некому — так будет всегда: паника, а не зависание.</p>
<div class="box note"><div class="h">Нативная среда</div><pre>Нужен нативный планировщик для обнаружения взаимного ожидания задач; одностековая песочница не возобновляет эти задачи.</pre></div>
<div class="code"><pre class="k">fun wait_for(ch: &amp;chan[int]) {
    _ = ch.recv()
}

fun main() {
    a := chan[int](1)
    b := chan[int](1)
    task wait_for(a.clone())
    task wait_for(b.clone())
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: task: задачи ждут друг друга: все стоят на каналах, а послать или забрать некому (так будет всегда)
стек (последний вызов — сверху):
  kr_task_wait_all — std:runtime_task.k:577</pre></div>
</div></details>

<details><summary>ждать некого: все задачи стоят на каналах, ни один поток не работает — так будет всегда <span>— p14_group_deadlock.k</span></summary><div class="inner">
<p>main ждёт group, а задачи ждут, пока main заберёт из канала (места на 2): ждать некого — понятная паника, а не вечное зависание (заметно и тогда, когда задачи встали позже main).</p>
<div class="box note"><div class="h">Нативная среда</div><pre>Нужен нативный запуск: тест помечен «не для: web».</pre></div>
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
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:7:5: ждать некого: все задачи стоят на каналах, ни один поток не работает — так будет всегда
стек (последний вызов — сверху):
  runtime_task.kr_wait_stalled — std:runtime_task.k:2675
  kr_wait_thread_run — std:runtime_task.k:2750
  kr_wait_thread — std:runtime_task.k:2776
  kr_select_blocking — std:runtime_task.k:2386
  kr_select — std:runtime_task.k:2410
  kr_chan_recv — std:runtime_task.k:2443
  kr_group_receive_firm — std:runtime_task.k:2645
  main — пример.k:17</pre></div>
</div></details>

<details><summary>box пуст: в нём ещё ничего не лежит (b = box(...)) <span>— p15_box_empty.k</span></summary><div class="inner">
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
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:12:21: box пуст: в нём ещё ничего не лежит (b = box(...))
стек (последний вызов — сверху):
  main — пример.k:13</pre></div>
</div></details>

<details><summary>в процедуре-значении ничего нет: ей не дали процедуру (f = имя или fun(...) { }) <span>— p16_proc_empty.k</span></summary><div class="inner">
<div class="code"><pre class="k">package main

struct Button {
    text: string,
    on_click: fun()
}

fun main() {
    b: Button = {text: "ничего"}
    b.on_click()
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:10:15: в процедуре-значении ничего нет: ей не дали процедуру (f = имя или fun(...) { })
стек (последний вызов — сверху):
  main — пример.k:10</pre></div>
</div></details>

<details><summary>индекс 3 за пределами (длина 3) <span>— p17_array_2d_index.k</span></summary><div class="inner">
<p>Второй индекс проверяется так же, как первый.</p>
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    g: int[2][3] = {}
    j := 3
    fmt.println("{g[1][j]}")
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:6:23: индекс 3 за пределами (длина 3)
стек (последний вызов — сверху):
  main — пример.k:7</pre></div>
</div></details>

<details><summary>ждать канал внутри lock нельзя: пока ждут, mutex стоит закрытым (и задача может продолжить на другом потоке) — выйдите из lock, потом ждите <span>— p18_wait_in_lock.k</span></summary><div class="inner">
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
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:1:45: ждать канал внутри lock нельзя: пока ждут, mutex стоит закрытым (и задача может продолжить на другом потоке) — выйдите из lock, потом ждите
стек (последний вызов — сверху):
  kr_select_blocking — std:runtime_task.k:2354
  kr_select — std:runtime_task.k:2410
  kr_chan_recv — std:runtime_task.k:2443
  receive — пример.k:1
  call_with_lock — пример.k:6
  main — пример.k:16</pre></div>
</div></details>

<details><summary>lock внутри lock того же mutex: он ждал бы сам себя <span>— p19_lock_in_lock.k</span></summary><div class="inner">
<p>lock внутри lock того же mutex — он ждал бы сам себя.</p>
<div class="code"><pre class="k">fun main() {
    m := mutex[int](0)
    m2 := m.clone()
    lock *m {
        lock v := *m2 {
            v += 1
        }
    }
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:5:23: lock внутри lock того же mutex: он ждал бы сам себя
стек (последний вызов — сверху):
  kr_mutex_enter — std:runtime_task.k:2922
  main — пример.k:7</pre></div>
</div></details>

<details><summary>задачи нет: её уже дождались (wait — один раз) или не запускали <span>— p20_wait_twice.k</span></summary><div class="inner">
<p>Результат задачи берут один раз.</p>
<div class="code"><pre class="k">import "std:fmt"

fun sq(x: int) -&gt; int {
    return x * x
}

fun main() {
    h := task sq(3)
    fmt.println("{h.wait()}")
    fmt.println("{h.wait()}")
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:10:25: задачи нет: её уже дождались (wait — один раз) или не запускали
стек (последний вызов — сверху):
  main — пример.k:10</pre></div>
</div></details>

<details><summary>часть [1..5] вне списка (len 3) <span>— p21_slice_bounds.k</span></summary><div class="inner">
<p>Границы части проверяются.</p>
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    xs: list[int] = {1, 2, 3}
    i := 5
    p := xs[1..i]
    fmt.println("{p.len}")
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:6:12: часть [1..5] вне списка (len 3)
стек (последний вызов — сверху):
  main — пример.k:9</pre></div>
</div></details>

<details><summary>индекс -1 за пределами (длина 3) <span>— p22_index_after_check.k</span></summary><div class="inner">
<p>if i &lt; xs.len не говорит, что i &gt;= 0: проверка остаётся.</p>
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
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:5:18: индекс -1 за пределами (длина 3)
стек (последний вызов — сверху):
  at — пример.k:5
  main — пример.k:12</pre></div>
</div></details>

<details><summary>деление на ноль <span>— p23_task_result_panic.k</span></summary><div class="inner">
<p>Паника в задаче завершает весь процесс в месте ошибки.</p>
<div class="code"><pre class="k">import "std:fmt"

fun count(n: int) -&gt; int {
    return 10 / n
}

fun main() {
    h := task count(0)
    fmt.println("{h.wait()}")
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:15: деление на ноль
стек (последний вызов — сверху):
  count — пример.k:4
  kr_life_main — std:runtime_task.k:1400</pre></div>
</div></details>

<details><summary>индекс 7 за пределами (длина 3) <span>— p24_on_panic.k</span></summary><div class="inner">
<p>on_panic: что программа делает перед остановкой при панике — сохранить, записать отчёт.</p>
<div class="code"><pre class="k">import "std:fmt"

fun on_panic(message: &amp;string) {
    fmt.println("сохранено перед выходом: {message}")
}

fun main() {
    nums: list[int] = {1, 2, 3}
    i := 7
    fmt.println("{nums[i]}")
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:10:23: индекс 7 за пределами (длина 3)
стек (последний вызов — сверху):
  main — пример.k:11</pre></div>
</div></details>

<details><summary>индекс 5 за пределами (длина 2) <span>— p25_remove_out_of_range.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {1, 2}
    _ = xs.remove(5)
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:3:18: индекс 5 за пределами (длина 2)
стек (последний вызов — сверху):
  main — пример.k:3</pre></div>
</div></details>

<details><summary>в Dir нет значения 7: их 2, от 0 до 1 <span>— p26_enum_out_of_range.k</span></summary><div class="inner">
<div class="code"><pre class="k">enum Dir {
    Up
    Down
}

fun main() {
    n := 7
    d := Dir(n)
    _ = d
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:8:13: в Dir нет значения 7: их 2, от 0 до 1
стек (последний вызов — сверху):
  main — пример.k:8</pre></div>
</div></details>

<details><summary>по этой ручке элемента нет (удалён — или ручка другого pool): p.has(h) или if &amp;e := p.get(h) — проверить <span>— p27_pool_foreign_handle.k</span></summary><div class="inner">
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
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:10:6: по этой ручке элемента нет (удалён — или ручка другого pool): p.has(h) или if &amp;e := p.get(h) — проверить
стек (последний вызов — сверху):
  main — пример.k:10</pre></div>
</div></details>

<details><summary>close у закрытого канала: закрывает один — тот, кто шлёт <span>— p28_chan_close_twice.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    c := chan[int](1)
    c.close()
    c.close()
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:12: close у закрытого канала: закрывает один — тот, кто шлёт
стек (последний вызов — сверху):
  main — пример.k:4</pre></div>
</div></details>

<details><summary>300 не помещается в u8 (по кругу, нарочно, — x as u8) <span>— p29_narrow_conversion.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    n := 300
    b := u8(n)
    _ = b
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:3:12: 300 не помещается в u8 (по кругу, нарочно, — x as u8)
стек (последний вызов — сверху):
  main — пример.k:3</pre></div>
</div></details>

<details><summary>часть [0..1] режет букву посередине (байт 1 — внутри буквы UTF-8): по буквам — for i, c in s; байты как есть — в unsafe { } <span>— p30_slice_mid_letter.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:fmt"

fun main() {
    s := "Пуск"
    fmt.println(s[0..1])
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:5:18: часть [0..1] режет букву посередине (байт 1 — внутри буквы UTF-8): по буквам — for i, c in s; байты как есть — в unsafe { }
стек (последний вызов — сверху):
  main — пример.k:9</pre></div>
</div></details>

<details><summary>в Format нет значения с числом 5 <span>— p31_enum_value.k</span></summary><div class="inner">
<div class="code"><pre class="k">enum Format u32 {
    RGBA8 = 37
    BGRA8 = 44
}

fun main() {
    n := 5
    f := Format(n)
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:8:16: в Format нет значения с числом 5
стек (последний вызов — сверху):
  main — пример.k:8</pre></div>
</div></details>

<details><summary>Shape отсутствует <span>— p32_union_switch_nil.k</span></summary><div class="inner">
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
        panic("Shape отсутствует")
    }
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:28:14: Shape отсутствует
стек (последний вызов — сверху):
  main — пример.k:28</pre></div>
</div></details>

<details><summary>переполнение при делении MIN / -1 <span>— p33_divmin.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := -9223372036854775807 - 1
    b := -1
    _ = a / b
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:11: переполнение при делении MIN / -1
стек (последний вызов — сверху):
  main — пример.k:4</pre></div>
</div></details>

<details><summary>переполнение при делении MIN / -1 <span>— p33_divmin8.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := i8(-128)
    b := i8(-1)
    _ = a / b
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:11: переполнение при делении MIN / -1
стек (последний вызов — сверху):
  main — пример.k:4</pre></div>
</div></details>

<details><summary>сдвиг: число разрядов вне диапазона <span>— p33_shift32.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := u32(1)
    n := 40
    _ = a &lt;&lt; n
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:11: сдвиг: число разрядов вне диапазона
стек (последний вызов — сверху):
  main — пример.k:4</pre></div>
</div></details>

<details><summary>сдвиг: число разрядов вне диапазона <span>— p33_shift64.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := 1
    n := 64
    _ = a &lt;&lt; n
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:11: сдвиг: число разрядов вне диапазона
стек (последний вызов — сверху):
  main — пример.k:4</pre></div>
</div></details>

<details><summary>сдвиг: число разрядов вне диапазона <span>— p33_shift_assign.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    value := u32(1)
    count := 40
    value &lt;&lt;= count
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:5: сдвиг: число разрядов вне диапазона
стек (последний вызов — сверху):
  main — пример.k:4</pre></div>
</div></details>

<details><summary>сдвиг: число разрядов вне диапазона <span>— p33_shiftnegative.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := 1
    n := -1
    _ = a &lt;&lt; n
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:11: сдвиг: число разрядов вне диапазона
стек (последний вызов — сверху):
  main — пример.k:4</pre></div>
</div></details>

<details><summary>сдвиг: число разрядов вне диапазона <span>— p33_shiftright.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    a := 1
    n := 64
    _ = a &gt;&gt; n
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:11: сдвиг: число разрядов вне диапазона
стек (последний вызов — сверху):
  main — пример.k:4</pre></div>
</div></details>

<details><summary>неверный JSON-фрагмент; сначала проверьте его через json.decode <span>— p34_json_raw_invalid.k</span></summary><div class="inner">
<div class="code"><pre class="k">import "std:json"

fun main() {
    value: json.Raw = {text: "[1,]"}
    _ = json.encode(value)
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: json.Raw: неверный JSON-фрагмент; сначала проверьте его через json.decode
стек (последний вызов — сверху):
  main — пример.k:5</pre></div>
</div></details>

<details><summary>reserve(n): map capacity does not fit <span>— p35_map_reserve_negative.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, int] = {}
    m.reserve(-1)
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:3:14: reserve(n): map capacity does not fit
стек (последний вызов — сверху):
  main — пример.k:3</pre></div>
</div></details>

<details><summary>reserve(n): map capacity does not fit <span>— p36_map_reserve_overflow.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m: map[int, int] = {}
    m.reserve(9223372036854775807)
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:3:14: reserve(n): map capacity does not fit
стек (последний вызов — сверху):
  main — пример.k:3</pre></div>
</div></details>

<details><summary>неверная ёмкость строки <span>— p36_string_reserve_negative.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    text: string = {}
    text.reserve(-1)
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: string.reserve: неверная ёмкость строки
стек (последний вызов — сверху):
  main — пример.k:3</pre></div>
</div></details>

<details><summary>индекс 0 за пределами (длина 0) <span>— p36_string_reserve_receiver_replaced.k</span></summary><div class="inner">
<div class="code"><pre class="k">names: list[string] = {}

fun erase() -&gt; int {
    names = {}
    return 64
}

fun main() {
    names.push("a")
    names[0].reserve(erase())
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:10:10: индекс 0 за пределами (длина 0)
стек (последний вызов — сверху):
  main — пример.k:10</pre></div>
</div></details>

<details><summary>parallel for: диапазон слишком велик <span>— p37_parallel_range_large.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    high: u64 = 18446744073709551615
    parallel for i in 0..=high {
        assert(false)
    }
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:3:23: parallel for: диапазон слишком велик
стек (последний вызов — сверху):
  main — пример.k:6</pre></div>
</div></details>

<details><summary>переполнение: 9223372036854775807 + 1 не помещается в i64 <span>— p37_parallel_sum_overflow.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    sum: int = 9223372036854775807
    parallel for i in 0..1 {
        sum += 1
    }
    _ = sum
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:3:14: переполнение: 9223372036854775807 + 1 не помещается в i64
стек (последний вызов — сверху):
  main — пример.k:8</pre></div>
</div></details>

<details><summary>включительная граница среза слишком велика <span>— p37_slice_inclusive_max.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    text := "ab"
    hi: int = 9223372036854775807
    _ = text[0..=hi]
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:15: включительная граница среза слишком велика
стек (последний вызов — сверху):
  main — пример.k:7</pre></div>
</div></details>

<details><summary>граница среза вне диапазона int <span>— p37_slice_unsigned_end.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    xs: list[int] = {1, 2}
    hi: u64 = 18446744073709551615
    part := &amp;xs[0..=hi]
    _ = part
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:21: граница среза вне диапазона int
стек (последний вызов — сверху):
  main — пример.k:6</pre></div>
</div></details>

<details><summary>fatal task <span>— p37_task_panic_fatal.k</span></summary><div class="inner">
<p>Паника задачи не превращается в fail и не даёт продолжить после wait().</p>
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
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:10: fatal task
стек (последний вызов — сверху):
  fail — пример.k:4
  kr_life_main — std:runtime_task.k:1400</pre></div>
</div></details>

<details><summary>lock внутри lock того же mutex: он ждал бы сам себя <span>— p38_reader_reentrant.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m := mutex[int](0)
    alias := m.clone()
    lock &amp;m {
        lock *alias {
            alias = m + 1
        }
    }
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:5:21: lock внутри lock того же mutex: он ждал бы сам себя
стек (последний вызов — сверху):
  kr_mutex_rw_enter — std:runtime_task.k:2971
  main — пример.k:8</pre></div>
</div></details>

<details><summary>fatal step <span>— p38_step_panic_fatal.k</span></summary><div class="inner">
<p>Паника задачи после ожидания тоже завершает процесс.</p>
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
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:4:10: fatal step
стек (последний вызов — сверху):
  sbody_k.fail — пример.k:4
  stask_k.fail — пример.k:11
  kr_life_enter — std:runtime_task.k:1412
  kr_task_run_on — std:runtime_task.k:516
  kr_task_worker — std:runtime_task.k:762</pre></div>
</div></details>

<details><summary>item 17 failed <span>— p39_private_row_failure.k</span></summary><div class="inner">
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
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:11:14: item 17 failed
стек (последний вызов — сверху):
  item — пример.k:11
  row — пример.k:19
  main — пример.k:27</pre></div>
</div></details>

<details><summary>lock внутри lock того же mutex: он ждал бы сам себя <span>— p39_writer_reentrant.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    m := mutex[int](0)
    alias := m.clone()
    lock *m {
        lock &amp;alias {
            m = alias + 1
        }
    }
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:5:21: lock внутри lock того же mutex: он ждал бы сам себя
стек (последний вызов — сверху):
  kr_mutex_rw_enter — std:runtime_task.k:2971
  main — пример.k:8</pre></div>
</div></details>

<details><summary>слишком большая ёмкость канала <span>— p40_chan_capacity.k</span></summary><div class="inner">
<div class="code"><pre class="k">fun main() {
    ch := chan[int](9223372036854775807)
    ch.close()
}</pre></div>
<div class="box panic"><div class="h">Паника</div><pre>panic: пример.k:2:11: слишком большая ёмкость канала
стек (последний вызов — сверху):
  kr_chan_new — std:runtime_task.k:1562
  main — пример.k:2</pre></div>
</div></details>

</div>
