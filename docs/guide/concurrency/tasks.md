## Задачи и каналы

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#tasks)

Как горутины в Go: `task f(x)` запускает процедуру и не ждёт её; задачи обмениваются значениями по каналам. Это часть языка — `import` не нужен. Задачи лёгкие: задача, которая ждёт только в своём теле (не в процедурах, которые зовёт), делается шагами, как `async` в Rust и C#, — без своего стека, ждущая занимает 144 байта (миллион ждущих — около 0,14 ГБ, в Go — 2,5 ГБ); остальные — со стеком, меньше килобайта. Их выполняют потоки — по одному на ядро; задача после ожидания может продолжить на другом. Задача, которая считает дольше 10 мс без ожиданий, уступает поток другим и потом продолжает (циклы проверяют это сами — дёшево). Программа в конце ждёт все задачи.

```k run
import "std:fmt"

fun worker(id: int, jobs: &chan[int], out: &chan[int]) {
    for n in &jobs {                      // пока канал не закрыт и не пуст
        out.send(n * n)
    }
}

fun main() {
    jobs := chan[int](16)                // место на 16 значений
    out := chan[int](16)
    for id in 0..3 {
        task worker(id, &jobs, &out)
    }
    for n in 1..=5 {
        jobs.send(n)
    }
    jobs.close()
    total := 0
    for _ in 0..5 {
        total += out.recv() or 0
    }
    fmt.println("сумма квадратов: {total}")
}
```

- `chan[T](n)`: `send(x)` (ждёт, пока есть место; `x` уходит), `recv()` — `T?` (`none`, когда канал закрыт и пуст), `close()`, `try_recv()` — без ожидания (для игрового цикла).
- `chan[T](0)` — без места: из рук в руки. `send` ждёт, пока значение заберут, `recv` — пока
  дадут; вернулся `send` — значит, его уже взяли (как канал без буфера в Go). С местом
  (`chan[T](n)`) отправитель идёт дальше, не дожидаясь.

Нативный планировщик задач: канал без буфера требует передачи управления между задачами.

```k run native requires=Нативный планировщик задач: канал без буфера требует передачи управления между задачами.
import "std:fmt"

fun taker(ball: &chan[string], said: &chan[string]) {
    b := ball.recv() or ""
    said.send("взял {b}")
}

fun main() {
    ball := chan[string](0)
    said := chan[string](1)
    task taker(&ball, &said)
    ball.send("мяч")                      // ждёт, пока taker возьмёт
    fmt.println(said.recv() or "")
}
```
- В задачу уходит своё (по значению), числа копируются; канал, `mutex`, `atomic` — общие. Изменяемые глобальные нельзя.
- Если `main` ждёт канал, а помочь некому, программа не зависает, а падает с объяснением «ждать некого».

Проверка передачи работает и для вложенных типов. Список собственных строк можно
передать целиком. Если в записи лежит сырой указатель, то при передаче записи
в задачу, поток или канал компилятор укажет поле. Это касается и результата,
который забирают через `wait()`.

**Ожидается ошибка компиляции**

```k error
struct Packet {
    address: ptr[int]
}

fun main() {
    queue := chan[list[Packet]](1)
    queue.close()
}
```

**Ожидается ошибка компиляции**

```k error
seen := 0

fun work(x: int) {
    seen += x
}

fun main() {
    task work(1)
}
```

### Две задачи

Оба вычисления запускаются до первого `wait()`. Здесь результат равен 25. Для такой короткой работы создавать задачи обычно дороже, чем просто перемножить числа.

```k run id=two-squares
import "std:fmt"

fun square(n: int) -> int = n * n

fun main() {
    left := task square(3)
    right := task square(4)
    fmt.println(left.wait() + right.wait())
}
```

### Результат задачи

`h := task f(x)` — `task[T]`: задача пошла, результат потом. `h.wait()` ждёт и отдаёт (один раз), `h.ready()` — готов ли (не ждёт) — для загрузки между кадрами.

```k run
import "std:fmt"

fun sum_part(k: int) -> int {
    t := 0
    for i in 0..1000 {
        t += i * k
    }
    return t
}

fun main() {
    parts: list[task[int]]
    for k in 1..=4 {
        parts.push(task sum_part(k))
    }
    total := 0
    for p in *parts {
        total += p.wait()
    }
    fmt.println("{total}")
}
```

**Ожидается ошибка компиляции**

```k error
fun sq(x: int) -> int {
    return x * x
}

fun main() {
    task sq(3)
}
```

### select

Ждёт сразу несколько каналов и берёт первый, который может. `after(сек)` — канал, в который через столько секунд придёт `true`; `default` — ничего не готово, не ждать.

```k run
import "std:fmt"

fun main() {
    inbox := chan[string](4)
    inbox.send("привет")
    for round in 0..2 {
        select {
        case msg := inbox.recv():
            fmt.println("пришло: {msg or "-"}")
        case after(0.05):
            fmt.println("время вышло")
        }
    }
}
```

### group

`group { }` ждёт свои задачи: все `task`, запущенные внутри, кончатся до выхода из блока. Для задач с результатом `void or string` группа возвращает `void or string`: `ok` после общего успеха либо первую ошибку `fail message`. Результат группы требует обработки.

```k run
import "std:fmt"

fun load(name: string) -> void or string {         // в задачу — своё
    if name == "звук" {
        return fail "нет файла {name}.ogg"
    }
    return ok
}

fun main() {
    pending := group {
        task load("уровень")
        task load("звук")
    }
    switch reason in pending {
    case ok:
        fmt.println("всё загружено")
    case fail:
        fmt.println(reason)
    }
}
```

`group(timeout: 2.0) { }` — то же, но со сроком: когда он вышел (или одна из задач кончилась ошибкой), задачи группы видят `task.stopping()` и выходят сами — силой никто не останавливает. `group` по-прежнему ждёт их всех; срок сам по себе не ошибка — задача решает, вернуть `fail message` или `ok`.

```k run
import "std:fmt"
import "std:time"

fun load_chunk(n: int) -> void or string {
    for step in 0..n * 10 {
        if task.stopping() {
            return fail "кусок {n}: не успел"
        }
        time.sleep(0.01)
    }
    return ok
}

fun main() {
    pending := group(timeout: 0.15) {
        task load_chunk(1)               // 0.1 с — успеет
        task load_chunk(5)               // 0.5 с — нет
    }
    switch reason in pending {
    case ok:
        fmt.println("всё загружено")
    case fail:
        fmt.println(reason)
    }
}
```

- `task.stopping()` вне задачи группы — всегда `false`; группа внутри задачи группы останавливается вместе с внешней.
- Первая ошибка останавливает и `group { }` без срока: остальным незачем доделывать.
- Ожидание остановка тоже обрывает: задача группы, которая стоит на `recv`, получает `none`, на `send` — значение не уходит, `time.sleep` и ожидание сокета кончаются сразу. Так обработчик запроса не висит на клиенте, который пропал. Не обрываются только `group { }` внутри (свои задачи она дожидается) и `h.wait()`.

### mutex и atomic

Общие изменяемые данные: `mutex[T]` — значение под замком, `atomic[int]` — число, которое меняется разом. Значение `mutex` есть только внутри `lock *m { }`: забыть открыть замок или унести ссылку нельзя.

```k run
import "std:fmt"

struct Stats {
    hits: int
    names: list[string]
}

fun work(id: int, stats: &mutex[Stats], count: &atomic[int]) {
    lock *stats {                          // внутри stats — само значение
        stats.hits += 1
        stats.names.push("задача")
    }
    count.add(1)                          // разом, без lock
}

fun main() {
    stats := mutex[Stats]({})
    count := atomic[int](0)
    group {
        for i in 0..8 {
            task work(i, &stats, &count)
        }
    }
    lock *stats {
        fmt.println("{stats.hits} {stats.names.len} {count.load()}")
    }
}
```

- Внутри `lock` не ждут каналов и задач — это паника: mutex стоял бы закрытым.
- `lock` того же mutex внутри его `lock` — паника, а не вечное ожидание.
- `atomic[T]` — для целых и `bool`: `load store add swap compare_swap`.

Для одновременного чтения одного значения есть `lock &stats`. Читатели
работают параллельно. Обычный `lock` ждёт их выхода и получает исключительный
доступ. Внутри обоих блоков действуют правила ожидания и повторного захвата.

Нативный запуск с потоками.

```k run native id=lock-readers requires=Нативный запуск с потоками.
import "std:fmt"

struct Counters {
    visits: int
}

fun visits(stats: &mutex[Counters]) -> int {
    lock current := &stats {
        return current.visits
    }
}

fun main() {
    stats := mutex[Counters]({})
    lock *stats {
        stats.visits += 1
    }
    fmt.println(visits(&stats))
}
```

Короткая запись `lock &stats { ... }` даёт тот же доступ для чтения.
Попытку изменить поле, переместить его из значения или передать через `*`
отклоняет компилятор. Для сохранения результата вне блока скопируйте нужные
данные. Для записи выйдите из блока и повторно проверьте условие под `lock`.

### shared: только читать

`shared[T]` — данные, которые загрузили один раз и потом только читают со всех ядер: уровень, ассеты, таблицы. Копии нет: задаче и потоку отдаётся тот же `shared`, держателем больше; освобождает последний. Читается насквозь, как `box`: `lv.tiles`, `lv.name`; где ждут `T` для чтения, подходит как есть. Менять не может никто — поэтому и замок не нужен.

```k run
import "std:fmt"

struct Tile {
    kind: int
    height: int
}

struct Level {
    name: string
    tiles: list[Tile]
}

fun count_kind(lv: &shared[Level], kind: int, out: &chan[int]) {
    n := 0
    for t in &lv.tiles {
        if t.kind == kind {
            n += 1
        }
    }
    out.send(n)
}

fun total(lv: &Level) -> int {           // читает Level — shared[Level] подходит
    s := 0
    for t in &lv.tiles {
        s += t.height
    }
    return s
}

fun main() {
    l := Level{name: "цех"}
    for i in 0..300 {
        l.tiles.push(Tile{kind: i % 3, height: i})
    }
    lv := shared[Level](l)              // l ушёл внутрь
    out := chan[int](3)
    for k in 0..3 {
        task count_kind(&lv, k, &out)
    }
    n := 0
    for k in 0..3 {
        n += out.recv() or 0
    }
    fmt.println("{lv.name}: {n} клеток, высота {total(lv)}")
}
```

**Ожидается ошибка компиляции**

```k error
struct Level {
    hp: int
}

fun main() {
    lv := shared[Level](Level{hp: 3})
    lv.hp = 5
}
```

### Правила: задачи

#### Изменяемые глобальные из задачи не трогают — результат возвращают или шлют в канал
**Ожидается ошибка компиляции**

```k error
seen := 0

fun work(x: int) {
    seen += x
}

fun main() {
    task work(1)
}
```
```k run
import "std:fmt"

fun work(x: int) -> int {
    return x * 10
}

fun main() {
    h := task work(4)
    fmt.println("{h.wait()}")
}
```

#### Результат задачи не теряют: h := task f(), потом h.wait()
**Ожидается ошибка компиляции**

```k error
fun work(x: int) -> int {
    return x * 10
}

fun main() {
    task work(4)
}
```
```k run
import "std:fmt"

fun work(x: int) -> int {
    return x * 10
}

fun main() {
    parts: list[task[int]]
    for k in 1..=3 {
        parts.push(task work(k))
    }
    total := 0
    for p in *parts {
        total += p.wait()
    }
    fmt.println("{total}")
}
```
