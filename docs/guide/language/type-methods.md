## Методы у типов

[Открыть в интерактивной книге](https://aamorous.github.io/kontur-lang/#type-methods)

Через точку доступны встроенные операции `xs.push(x)`, `frame.reset()` и `m.remove(k)`. В `button.on_click()` вызывается само поле-функция. Обычную функцию `fun price(order: &Order) -> int` можно вызвать как `price(order)` или `order.price()`.

`xs.map(project)` строит новый список. Функция получает каждый элемент по порядку и может вернуть значение другого типа. Операция доступна без импорта.

```k run
struct Order {
    price: int
}

fun price(order: &Order) -> int = order.price

fun main() {
    orders: list[Order] = {{price: 1200}, {price: 300}}
    prices := orders.map(price)
    assert(prices.len == 2 && prices[0] == 1200 && prices[1] == 300)
}
```

<details>
<summary><code>Любой тип · clone()</code></summary>

```k
import "std:fmt"

struct Hero {
    name: string
    bag: list[string]
}

fun main() {
    a := Hero{name: "Аня"}
    a.bag.push("зелье")
    b := a.clone()              // глубокая копия: и строка, и список
    b.bag.push("меч")
    fmt.println("{a.bag.len} {b.bag.len}")
}
```

</details>

<details>
<summary><code>Любой тип · take()</code></summary>

```k
import "std:fmt"

fun main() {
    nums: list[int] = {1, 2, 3}
    mine := nums.take()         // забрали, на месте — пустой
    fmt.println("{mine.len} {nums.len}")
    old := mine.take({9})       // прежний список наружу, новый остаётся в mine
    fmt.println("{old.len} {mine.len} {mine[0]}")
    count := 3
    previous := count.take(7)   // Copy: с аргументом источник тоже заменяется
    fmt.println("{previous} {count}")
}
```

</details>

<details>
<summary><code>string · len</code></summary>

```k
import "std:fmt"

fun main() {
    s := "лес"
    fmt.println("{s.len}")      // байты: кириллица — по 2
}
```

</details>

<details>
<summary><code>string · push(x)</code></summary>

```k
import "std:fmt"

fun main() {
    s := "уровень".clone()
    s.push(" 2")
    s.push('!')
    fmt.println("{s}")
}
```

</details>

<details>
<summary><code>string · s[a..b]</code></summary>

```k
import "std:fmt"

fun main() {
    s := "Пуск игры"
    first := s[0..8]            // кусок без копии (по байтам)
    fmt.println("[{first}]")
}
```

</details>

<details>
<summary><code>list[T] · len</code></summary>

```k
import "std:fmt"

fun main() {
    nums: list[int] = {4, 5, 6}
    fmt.println("{nums.len}")
}
```

</details>

<details>
<summary><code>list[T] · get(i)</code></summary>

```k
import "std:fmt"

fun main() {
    hp: list[int] = {30, 10}
    a := hp.get(1) or 0
    b := hp.get(9) or -1        // номера нет — запасное
    fmt.println("{a} {b}")
}
```

</details>

<details>
<summary><code>list[T] · push(x)</code></summary>

```k
import "std:fmt"

fun main() {
    nums: list[int]
    nums.push(7)
    nums.push(8)
    fmt.println("{nums.len} {nums[1]}")
}
```

</details>

<details>
<summary><code>list[T] · pop()</code></summary>

```k
import "std:fmt"

fun main() {
    stack: list[int] = {1, 2}
    top := stack.pop() or -1
    fmt.println("{top} {stack.len}")
}
```

</details>

<details>
<summary><code>list[T] · clear()</code></summary>

```k
import "std:fmt"

fun main() {
    nums: list[int] = {1, 2, 3}
    nums.clear()
    fmt.println("{nums.len}")
}
```

</details>

<details>
<summary><code>list[T] · xs[a..b]</code></summary>

```k
import "std:fmt"

fun main() {
    nums: list[int] = {10, 20, 30, 40}
    mid := nums[1..3]           // вид на часть, без копии
    fmt.println("{mid.len} {mid[0]}")
}
```

</details>

<details>
<summary><code>map[K, V] · len</code></summary>

```k
import "std:fmt"

fun main() {
    ages: map[string, int]
    ages["Аня"] = 30
    ages["Борис"] = 25
    fmt.println("{ages.len}")
}
```

</details>

<details>
<summary><code>map[K, V] · get(k)</code></summary>

```k
import "std:fmt"

fun main() {
    prices: map[string, int]
    prices["меч"] = 120
    sword := prices.get("меч") or 0
    bow := prices.get("лук") or 0
    fmt.println("{sword} {bow}")
}
```

</details>

<details>
<summary><code>map[K, V] · has(k)</code></summary>

```k
import "std:fmt"

fun main() {
    prices: map[string, int]
    prices["меч"] = 120
    fmt.println("{prices.has("меч")} {prices.has("лук")}")
}
```

</details>

<details>
<summary><code>map[K, V] · m[k] = v</code></summary>

```k
import "std:fmt"

fun main() {
    counts: map[string, int]
    counts["лес"] = 1
    counts["лес"] += 1          // += — от нуля, если ключа не было
    counts["река"] += 1
    fmt.println("{counts["лес"]} {counts["река"]}")
}
```

</details>

<details>
<summary><code>map[K, V] · remove(k)</code></summary>

```k
import "std:fmt"

fun main() {
    names: map[int, string]
    names[1] = "Аня"
    if n := names.remove(1) {     // вынуть: ключа больше нет
        fmt.println("{n} {names.len}")
    }
}
```

</details>

<details>
<summary><code>map[K, V] · clear()</code></summary>

```k
import "std:fmt"

fun main() {
    ages: map[string, int]
    ages["Аня"] = 30
    ages.clear()
    fmt.println("{ages.len}")
}
```

</details>

<details>
<summary><code>pool[T] · len</code></summary>

```k
import "std:fmt"

struct Enemy {
    hp: int
}

fun main() {
    enemies: pool[Enemy]
    _ = enemies.add(Enemy{hp: 10})
    b := enemies.add(Enemy{hp: 5})
    enemies.remove(b)
    fmt.println("{enemies.len}")    // живые
}
```

</details>

<details>
<summary><code>pool[T] · add(x)</code></summary>

```k
import "std:fmt"

struct Enemy {
    name: string
}

fun main() {
    enemies: pool[Enemy]
    orc := enemies.add(Enemy{name: "орк"})   // ручка: храните где угодно
    fmt.println("{enemies[orc].name}")
}
```

</details>

<details>
<summary><code>pool[T] · get(h)</code></summary>

```k
import "std:fmt"

struct Enemy {
    hp: int
}

fun main() {
    enemies: pool[Enemy]
    orc := enemies.add(Enemy{hp: 30})
    if e := *enemies.get(orc) {
        e.hp -= 10
    }
    fmt.println("{enemies[orc].hp}")
}
```

</details>

<details>
<summary><code>pool[T] · has(h)</code></summary>

```k
import "std:fmt"

struct Enemy {
    hp: int
}

fun main() {
    enemies: pool[Enemy]
    bat := enemies.add(Enemy{hp: 5})
    fmt.println("{enemies.has(bat)}")
    enemies.remove(bat)
    fmt.println("{enemies.has(bat)}")
}
```

</details>

<details>
<summary><code>pool[T] · remove(h)</code></summary>

```k
import "std:fmt"

struct Enemy {
    name: string
}

fun main() {
    enemies: pool[Enemy]
    orc := enemies.add(Enemy{name: "орк"})
    if e := enemies.remove(orc) {
        fmt.println("{e.name} {enemies.len}")
    }
}
```

</details>

<details>
<summary><code>pool[T] · clear()</code></summary>

```k
import "std:fmt"

fun main() {
    p: pool[int]
    _ = p.add(1)
    _ = p.add(2)
    p.clear()
    fmt.println("{p.len}")
}
```

</details>

<details>
<summary><code>set[E] · len</code></summary>

```k
import "std:fmt"

enum Button {
    Jump
    Run
}

fun main() {
    held: set[Button]
    held += Button.Jump
    fmt.println("{held.len}")
}
```

</details>

<details>
<summary><code>set[E] · has(x)</code></summary>

```k
import "std:fmt"

enum Button {
    Jump
    Run
}

fun main() {
    held: set[Button]
    held += Button.Run
    fmt.println("{held.has(Button.Run)} {held.has(Button.Jump)}")
}
```

</details>

<details>
<summary><code>set[E] · s += x</code></summary>

```k
import "std:fmt"

enum Button {
    Jump
    Run
}

fun main() {
    held: set[Button]
    held += Button.Jump
    held += Button.Run
    fmt.println("{held.len}")
}
```

</details>

<details>
<summary><code>set[E] · s -= x</code></summary>

```k
import "std:fmt"

enum Button {
    Jump
    Run
}

fun main() {
    held: set[Button] = {Button.Jump, Button.Run}
    held -= Button.Jump
    fmt.println("{held.len} {held.has(Button.Jump)}")
}
```

</details>

<details>
<summary><code>T[N] · len</code></summary>

```k
import "std:fmt"

fun main() {
    cells: bool[16]
    fmt.println("{cells.len}")
}
```

</details>

<details>
<summary><code>T[N] · a[i]</code></summary>

```k
import "std:fmt"

fun main() {
    a: int[4] = {1, 2, 3, 4}
    a[2] = 30
    fmt.println("{a[2]}")
}
```

</details>

<details>
<summary><code>chan[T] · send(x)</code></summary>

```k
import "std:fmt"

fun main() {
    ch := chan[int](2)
    ch.send(5)                  // ждёт, если места нет
    fmt.println("{ch.recv() or 0}")
}
```

</details>

<details>
<summary><code>chan[T] · recv()</code></summary>

```k
import "std:fmt"

fun worker(out: &chan[int]) {
    out.send(42)
}

fun main() {
    out := chan[int](1)
    task worker(&out)
    fmt.println("{out.recv() or 0}")   // ждёт значение
}
```

</details>

<details>
<summary><code>chan[T] · try_recv()</code></summary>

```k
import "std:fmt"

fun main() {
    ch := chan[int](1)
    a := ch.try_recv() or -1    // пусто — сразу none
    ch.send(7)
    b := ch.try_recv() or -1
    fmt.println("{a} {b}")
}
```

</details>

<details>
<summary><code>chan[T] · close()</code></summary>

```k
import "std:fmt"

fun main() {
    ch := chan[int](4)
    ch.send(1)
    ch.close()
    for n in &ch {               // до закрытия и пустоты
        fmt.println("{n}")
    }
}
```

</details>

<details>
<summary><code>task[T] · wait()</code></summary>

```k
import "std:fmt"

fun square(x: int) -> int {
    return x * x
}

fun main() {
    h := task square(7)
    fmt.println("{h.wait()}")
}
```

</details>

<details>
<summary><code>task[T] · ready()</code></summary>

```k
import "std:fmt"

fun square(x: int) -> int {
    return x * x
}

fun main() {
    h := task square(7)
    early := h.ready()          // не ждёт: в игре — проверить в кадре и идти дальше
    n := h.wait()               // ждёт и отдаёт результат
    _ = early
    fmt.println("{n}")
}
```

</details>

<details>
<summary><code>thread[T] · wait()</code></summary>

```k
import "std:fmt"

fun sum(n: int) -> int {
    t := 0
    for i in 0..n {
        t += i
    }
    return t
}

fun main() {
    t := thread sum(100)
    fmt.println("{t.wait()}")
}
```

</details>

<details>
<summary><code>atomic[T] · load()</code></summary>

```k
import "std:fmt"

fun main() {
    hits := atomic[int](3)
    fmt.println("{hits.load()}")
}
```

</details>

<details>
<summary><code>atomic[T] · store(x)</code></summary>

```k
import "std:fmt"

fun main() {
    hits := atomic[int](0)
    hits.store(10)
    fmt.println("{hits.load()}")
}
```

</details>

<details>
<summary><code>atomic[T] · add(n)</code></summary>

```k
import "std:fmt"

fun main() {
    hits := atomic[int](5)
    now := hits.add(2)          // новое значение
    fmt.println("{now} {hits.load()}")
}
```

</details>

<details>
<summary><code>atomic[T] · swap(x)</code></summary>

```k
import "std:fmt"

fun main() {
    hits := atomic[int](5)
    old := hits.swap(9)
    fmt.println("{old} {hits.load()}")
}
```

</details>

<details>
<summary><code>atomic[T] · compare_swap(a, b)</code></summary>

```k
import "std:fmt"

fun main() {
    hits := atomic[int](5)
    ok := hits.compare_swap(5, 6)    // было 5 — стало 6
    no := hits.compare_swap(5, 7)    // уже не 5 — не меняет
    fmt.println("{ok} {no} {hits.load()}")
}
```

</details>

<details>
<summary><code>arena · used()</code></summary>

```k
import "std:fmt"

fun main() {
    level: arena
    tiles: list[int] in level
    for i in 0..100 {
        tiles.push(i)
    }
    fmt.println("{level.used() > 0}")
}
```

</details>

<details>
<summary><code>arena · reserved()</code></summary>

```k
import "std:fmt"

fun main() {
    level: arena
    level.reserve(65536)
    fps := 120
    text: string in level = "FPS: {fps}"
    assert(text == "FPS: 120")
    fmt.println("{level.reserved() >= 65536}")
}
```

</details>

<details>
<summary><code>arena · peak()</code></summary>

```k
import "std:fmt"

fun main() {
    level: arena
    level.reserve(65536)
    fps := 120
    text: string in level = "FPS: {fps}"
    assert(text == "FPS: 120")
    fmt.println("{level.peak() > 0}")
}
```

</details>

<details>
<summary><code>arena · growths()</code></summary>

```k
import "std:fmt"

fun main() {
    level: arena
    level.reserve(65536)
    fps := 120
    text: string in level = "FPS: {fps}"
    assert(text == "FPS: 120")
    fmt.println("{level.growths() > 0}")
}
```

</details>

<details>
<summary><code>arena · reserve(bytes)</code></summary>

```k
import "std:fmt"

fun main() {
    level: arena
    level.reserve(65536)
    fps := 120
    text: string in level = "FPS: {fps}"
    assert(text == "FPS: 120")
    fmt.println("{level.reserved() >= 65536}")
}
```

</details>

<details>
<summary><code>arena · reset()</code></summary>

```k
import "std:fmt"

fun main() {
    level: arena
    tiles: list[int] in level
    tiles.push(1)
    level.reset()                // всё сразу; tiles — пуст
    fmt.println("{tiles.len}")
}
```

</details>

<details>
<summary><code>T? · x or y</code></summary>

```k
import "std:fmt"

fun main() {
    o: int? = none
    v := o or 5
    fmt.println("{v}")
}
```

</details>

<details>
<summary><code>T? · if v := x</code></summary>

```k
import "std:fmt"

fun main() {
    o: int? = 3
    if v := o {
        fmt.println("есть {v}")
    } else {
        fmt.println("нет")
    }
}
```

</details>

<details>
<summary><code>box[T], shared[T] · методы того, что внутри</code></summary>

```k
import "std:fmt"

struct Node {
    v: int
}

fun main() {
    b := box(Node{v: 6})
    b.v += 1                    // поля того, что внутри
    fmt.println("{b.v}")
}
```

</details>

<details>
<summary><code>box[T], shared[T] · clone() у shared</code></summary>

```k
import "std:fmt"

struct Level {
    name: string
}

fun main() {
    lv := shared[Level](Level{name: "цех"})
    other := lv.clone()         // ещё один держатель, без копии
    fmt.println("{other.name}")
}
```

</details>

<details>
<summary><code>map[K, V] · reserve(n)</code></summary>

```k
import "std:fmt"

fun main() {
    cells: map[ivec2, int]
    cells.reserve(1000)
    cells[ivec2{2, 3}] = 7
    fmt.println("{cells.len} {cells[ivec2{2, 3}]}")
}
```

</details>

<details>
<summary><code>T or E · r or fallback</code></summary>

```k
import "std:fmt"

fun divide(a: int, b: int) -> int or string {
    if b == 0 {
        return fail "деление на ноль"
    }
    return ok a / b
}

fun main() {
    n := divide(10, 0) or -1
    fmt.println(n)
}
```

</details>

<details>
<summary><code>T or E · switch r</code></summary>

```k
import "std:fmt"

fun read_count() -> int or string {
    return fail "данные недоступны"
}

fun main() {
    pending := read_count()
    switch result_value in pending {
    case ok:
        n := result_value
        fmt.println(n)
    case fail:
        reason := result_value
        fmt.println(reason)
    }
}
```

</details>

<details>
<summary><code>T or E · r?</code></summary>

```k
import "std:fmt"

fun read_count() -> int or string {
    return ok 42
}

fun main() -> void or string {
    n := read_count()?
    fmt.println(n)
    return ok
}
```

</details>

`.clone()` доступна у типов, поддерживающих стандартное клонирование;
`.take()` забирает значение из изменяемой переменной, поля или элемента.
У обычного Copy-значения обе операции просто копируют значение, сохраняя источник.
Из вида строки, списка или значения `.clone()` создаёт владельца.
У владельца `.clone()` копирует данные рекурсивно, без пользовательских вызовов.
Наличие операции проверяется и при подстановке обобщённого типа.
Арены и потоки не клонируются. Встроенная `.clone()` также запрещена,
если для неё нужно скопировать ресурс с `@drop` или `@resource`, в том числе
внутри списка или структуры.

Особое дублирование задают обычной явно вызванной функцией, например
`duplicate(value)` или `clone(value)`. Имя `clone` не подставляет её в `.clone()`
и не добавляет ограничений на сигнатуру; действуют обычные правила функций,
включая `pub`/`file`, перегрузки, обобщения и ошибки. Аннотации `@clone` нет.
Дублирование C-ресурса может использовать подходящую операцию C-библиотеки,
например `dup` или увеличение счётчика ссылок.
У `shared`, каналов, mutex и atomic `.clone()` создаёт ещё одного держателя общего
состояния, а не независимую копию содержимого.
Для владеющего значения `.take()` оставляет пустое состояние; его создание
должно быть разрешено в текущем пакете. Обычное перемещение такого состояния
не создаёт и конструкторов не вызывает.
`.take(replacement)` вместо пустого состояния записывает явно заданное новое
значение и возвращает прежнее. Замена вычисляется заранее и подчиняется обычным
правилам передачи владения и заимствований. У Copy-значения `.take()` просто
копирует, а `.take(replacement)` действительно меняет источник.

:::examples Примеры: методы у каждого типа

:::rule string: len, push, clear, reserve, clone, take
```k run
import "std:fmt"

fun main() {
    s := ("лес").clone()
    s.push("ной")
    copy := s.clone()
    copy.push('!')
    taken := s.take()                  // в s — пустая строка
    fmt.println("{taken} {copy} {copy.len} [{s}]")
}
```
:::

:::rule string: буфер для меняющегося текста
`reserve(n)` подготавливает ёмкость в байтах, сохраняя текст; `clear()` убирает
текст, сохраняя буфер. После подготовки `clear` + `push` не выделяют память,
пока новая строка помещается. Вид, параметр без `*` и `string in arena` только читают:
им эти операции недоступны. Живой вид на строку нельзя использовать после них.
При повторном увеличении буфер растёт геометрически; ёмкость может быть больше n.
Ёмкость вычисляется до получения адреса строки назначения: если это выражение
изменило содержащий строку список, обращение к элементу заново проверяется.

```k run
import "std:fmt"

fun main() {
    title: string
    title.reserve(64)
    for fps in 118..121 {
        title.clear()
        title.push("FPS: {fps}")
        fmt.println(title)
    }
}
```
:::

:::rule list: push, pop, get, remove, swap_remove, clear, clone, take
```k run
import "std:fmt"

fun main() {
    nums: list[int] = {1, 2}
    nums.push(3)
    last := nums.pop() or 0
    second := nums.get(1) or -1
    copy := nums.clone()
    first := copy.remove(0)
    nums.clear()
    fmt.println("{last} {second} {first} {copy.len} {nums.len}")
}
```
:::

:::rule map: get, has, remove, clear, take()
```k run
import "std:fmt"

fun main() {
    ages: map[string, int]
    ages["Аня"] = 30
    ages["Борис"] = 25
    a := ages.get("Аня") or 0
    known := ages.has("Вера")
    ages.remove("Борис")
    if b := ages.remove("Аня") {         // вынуть: ключа больше нет
        fmt.println("вынули {b}")
    }
    fmt.println("{a} {known} {ages.len}")
}
```
:::

:::rule set: += -= in, len
```k run
import "std:fmt"

enum Button {
    Jump
    Run
    Fire
}

fun main() {
    held: set[Button]
    held += Button.Jump
    held += Button.Fire
    held -= Button.Jump
    fmt.println("{held.len} {held.has(Button.Fire)} {held.has(Button.Jump)}")
}
```
:::

:::rule pool: add, get, has, remove, take()
```k run
import "std:fmt"

struct Enemy {
    name: string
    hp: int
}

fun main() {
    enemies: pool[Enemy]
    orc := enemies.add(Enemy{name: "орк", hp: 30})
    bat := enemies.add(Enemy{name: "мышь", hp: 5})
    if e := *enemies.get(orc) {
        e.hp -= 10
    }
    enemies.remove(bat)
    fmt.println("{enemies.has(bat)} {enemies.len}")
    if e := enemies.remove(orc) {
        fmt.println("{e.name}: {e.hp}")
    }
}
```
:::

:::rule структура: clone (глубокая), take
```k run
import "std:fmt"

struct Level {
    name: string
    enemies: list[int]
}

fun main() {
    l := Level{name: "лес"}
    l.enemies.push(5)
    backup := l.clone()                // всё внутри — тоже копия
    old := l.take()                    // в l — нулевое значение
    fmt.println("{backup.name} {old.enemies.len} [{l.name}] {l.enemies.len}")
}
```
:::

:::rule chan: send, recv, try_recv, close
```k run
import "std:fmt"

fun main() {
    ch := chan[int](4)
    ch.send(1)
    ch.send(2)
    ch.close()
    a := ch.recv() or 0
    b := ch.try_recv() or 0
    c := ch.recv() or -1               // закрыт и пуст — none
    fmt.println("{a} {b} {c}")
}
```
:::

:::rule task и thread: wait, ready
```k run
import "std:fmt"

fun square(x: int) -> int {
    return x * x
}

fun main() {
    h := task square(7)
    t := thread square(3)
    fmt.println("{h.wait()} {t.wait()}")
}
```
:::

:::rule atomic: load, store, add, swap, compare_swap
```k run
import "std:fmt"

fun main() {
    count := atomic[int](0)
    old := count.add(5)
    count.store(10)
    prev := count.swap(20)
    ok := count.compare_swap(20, 21)
    fmt.println("{old} {prev} {ok} {count.load()}")
}
```
:::

:::rule arena: used, reset; текстовая ошибка — обычная строка
```k run
import "std:fmt"

fun main() {
    level: arena
    tiles: list[int] in level
    for i in 0..100 {
        tiles.push(i)
    }
    fmt.println("занято: {level.used() > 0}")
    level.reset()                       // всё сразу; tiles теперь пуст
    e := "файл не найден"
    fmt.println("{tiles.len} {e}")
}
```
:::

:::
