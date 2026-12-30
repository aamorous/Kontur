## Коллекции

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#collections)

### list

У позиционного литерала без заданного типа элемент получает тип первого
выражения. Например, `xs := {1 + 1, 1}` выводится как `list[int]`.

```k run
import "std:fmt"

fun main() {
    nums: list[int]                    // пусто — ничего не выделено
    nums.push(3)
    nums.push(1)
    nums.push(2)
    ys: list[int] = {10, 20, 30}     // сразу с элементами — одно выделение
    last := nums.pop() or 0            // pop даёт int?: у пустого — none
    fmt.println("{nums.len} {nums[0]} {last} {ys[2]}")
    zs := ys.clone()                 // копия — только явно
    mid := zs.remove(1)              // вынуть: остальные сдвигаются, порядок тот же
    first := zs.swap_remove(0)       // вынуть сразу: на место встаёт последний
    ys.clear()
    fmt.println("{ys.len} {zs.len} {mid} {first}")
}
```

`xs.reserve(n)` заранее увеличивает вместимость без изменения длины и элементов;
`xs.cap` — текущая вместимость только для чтения. `clear()` сохраняет её. Это
работает для обычного списка, `list in arena` и `soa list`; вид списка не растёт.

```k run
import "std:fmt"

fun main() {
    xs: list[int]
    xs.reserve(100)
    for i in 0..100 {
        xs.push(i)
    }
    assert(xs.cap >= 100 && xs.len == 100)
    xs.clear()
    fmt.println(xs.len)
}
```

`remove(i)` и `swap_remove(i)` отдают элемент целиком — без копии, как `pop`. `remove` сдвигает остальные (O(n), порядок сохраняется: слоты сумки, строки чата), `swap_remove` ставит на место последний (сразу, порядок не важен: пули, частицы). Для сущностей, на которые держат ссылку, — `pool` и `handle`.

`xs.remove(i)`, `xs.swap_remove(i)` или `xs.pop()` отдельной строкой просто удаляет и
освобождает элемент; `_ =` необязателен. Индекс должен существовать — иначе
паника, как у `xs[i]`. `pop()` возвращает `T?`: у пустого списка — `none`.

Для `list` и массивов `==` / `!=` сравнивают длину и содержимое, а не адрес или
вместимость. Сравнение идёт по порядку, останавливается на первом различии и не
выделяет память. Поддерживаются вложенные списки, строки, optional и структуры
из сравнимых полей; ресурсы, map и pool так не сравнивают.

```k run
import "std:fmt"

fun main() {
    a: list[string] = {"раз", "два"}
    b := a.clone()
    fmt.println(a == b)
    b[1] = "три"
    fmt.println(a != b)
}
```

Индекс проверяется: выход за границы — паника, а не чужая память. Там, где индекс заведомо внутри, проверку компилятор снимает сам (см. «Скорость»).

**Ожидается паника при запуске**

```k panic
import "std:fmt"

fun main() {
    nums: list[int] = {1}
    i := 3
    fmt.println("{nums[i]}")
}
```

### Части nums[a..b]

Как `[:]` в Odin: вид на элементы, без копии. `nums[a..]`, `nums[..b]`, `nums[a..=b]`. Его читают, режут дальше и отдают в параметр только для чтения; свой список из него — `.clone()`. Процедура с результатом `-> &list[int]`, которая возвращает часть списка-параметра (`return xs[1..xs.len - 1]`), отдаёт такой же вид — как и кусок строки.

```k run
import "std:fmt"

fun sum(nums: &list[int]) -> int {
    t := 0
    for x in &nums {
        t += x
    }
    return t
}

fun main() {
    nums: list[int] = {1, 2, 3, 4, 5}
    mid := nums[1..4]
    fmt.println("{mid.len} {mid[0]} {sum(mid)} {sum(nums[3..])}")
    own_copy := mid.clone()
    fmt.println("{own_copy.len}")
}
```

Пока вид нужен, сам список не меняют — `push` мог бы его переселить:

**Ожидается ошибка компиляции**

```k error
import "std:fmt"

fun main() {
    nums: list[int] = {1, 2, 3}
    part := nums[1..]
    nums.push(4)
    fmt.println("{part[0]}")
}
```

`*nums[a..b]` — часть, через которую меняют: `sort.asc(*nums[2..5])` сортирует только эти
элементы, прямо в `nums`. Такую часть отдают в `xs: *list[T]`, если процедура не меняет длину
`xs` (`push`, `pop`, `remove`, `clear`, `xs = ...`) — ни сама, ни через то, чему его отдаёт.
Это компилятор видит сам, писать ничего не нужно; если меняет — ошибка с тем, где именно.
Как `&mut [T]` в Rust: элементы — свои, длина — нет. Две части одного списка в одном вызове —
только если они не пересекаются и это видно из границ: числа (`*nums[0..2], *nums[2..4]`) или
конец одной — начало другой (`*nums[..h], *nums[h..]`).

```k run
import "std:fmt"
import "std:sort"

fun fill(xs: *list[int], v: int) {
    for x in *xs {
        x = v
    }
}

fun main() {
    nums: list[int] = {9, 8, 7, 6, 5, 4}
    sort.asc(*nums[2..5])                        // 9 8 5 6 7 4
    fill(*nums[..2], 0)                          // 0 0 5 6 7 4
    fmt.println("{nums[0]} {nums[2]} {nums[4]}")
}
```

```k run
import "std:fmt"

fun swap_parts(a: *list[int], b: *list[int]) {
    for i in 0..a.len {
        t := a[i]
        a[i] = b[i]
        b[i] = t
    }
}

fun main() {
    nums: list[int] = {1, 2, 3, 4, 5, 6}
    h := nums.len / 2
    swap_parts(*nums[..h], *nums[h..])           // 4 5 6 1 2 3
    fmt.println("{nums[0]} {nums[3]}")
}
```

**Ожидается ошибка компиляции**

```k error
fun grow(xs: *list[int]) {
    xs.push(1)
}

fun main() {
    nums: list[int] = {1, 2, 3}
    grow(*nums[1..])        // grow меняет длину xs (push, …), а это часть чужого списка
}
```

### Массивы T[N]

Лежат на месте — на стеке или внутри структуры, без кучи. `T[N][M]` — сетка, всё одним куском.
Размер — постоянное целое от `1` до `2147483647`; большее значение даёт ошибку,
без усечения. Чтение `.len` или `len(a)` вычисляет источник ровно один раз,
даже если длина известна заранее: `make_array().len` вызывает `make_array()`.

```k run
import "std:fmt"

fun main() {
    a: int[4] = {1, 2, 3, 4}
    a[2] = 30
    grid: int[3][4]                  // 3 строки по 4
    grid[1][2] = 7
    total := 0
    for x in &a {
        total += x
    }
    fmt.println("{a.len} {total} {grid[1][2]} {grid.len} {grid[0].len}")
}
```

### map

`m.reserve(n)` заранее готовит место для n записей, не добавляя ключей и не меняя
`len`. Внутренние таблицы сохраняются после `clear()`. Для числовых ключей и
простых значений это позволяет заполнять map без выделений памяти в кадре.
Владеющие строки/списки по-прежнему требуют своей памяти. `reserve` может
перенести записи и уплотняет удалённые слоты: живой вид на значение map с ним
несовместим, как и с добавлением ключей.

```k run
import "std:fmt"

fun main() {
    cells: map[ivec2, int]
    cells.reserve(1000)
    for frame in 0..3 {
        cells.clear()
        for x in 0..100 {
            cells[ivec2{i32(x), i32(frame)}] = x
        }
    }
    fmt.println("{cells.len}")
}
```

```k run
import "std:fmt"

fun main() {
    counts: map[string, int]
    words: list[string] = {"лес", "река", "лес"}
    for w in &words { // += — от нуля, если ключа нет
        counts[w] += 1
    }
    counts["гора"] = 5
    fmt.println("{counts["лес"]} {counts.has("море")} {counts.len}")
    x := counts.get("море") or -1         // копия или none
    counts.remove("река")
    for k, v in &counts { // удаление могло изменить порядок
        fmt.print("{k}={v} ")
    }
    fmt.println("{x}")
}
```

Ключ — число, перечисление, `bool`, `string`, handle, вектор (`map[ivec2, Chunk]` —
клетки, чанки) или структура, массив, optional, union из таких значений. Списки
сравнимы, но ключами не служат; виды, указатели, контейнеры и ресурсы запрещены.
Hash учитывает активные поля без padding; равные ключи, включая +0 и -0, имеют
одинаковый hash. Строки ключа копируются при вставке:

```k run
struct Key {
    name: string
    region: int
}

fun main() {
    scores: map[Key, int]
    key := Key{name: "Алёша", region: 1}
    scores[key] = 10
    key.name = "другое имя"
    assert(scores[Key{name: "Алёша", region: 1}] == 10)
    assert(!scores.has(key))
}
```

Copy-ключ при вставке копируется обычным присваиванием. Явная `.clone()` карты
стандартным способом дублирует ключи и значения. Обычная функция `clone`
в обоих случаях не вызывается — для неё нужен отдельный прямой вызов:

```k run
copies: int = 0

struct Key {
    id: int
}

fun clone(value: &Key) -> Key {
    copies += 1
    return Key{id: value.id}
}

fun main() {
    key := Key{id: 7}
    same := key
    scores: map[Key, int]
    scores[same] = 10
    assert(copies == 0)
    duplicate := scores.clone()
    assert(copies == 0 && duplicate[key] == 10)
    copied_key := clone(key)
    assert(copies == 1 && copied_key.id == 7)
}
```

`m[k]` без ключа — паника; мягко — `m.get(k)` (`V?`) или `m.has(k)`.
`for v in m.get(k)` — ошибка: `get` ничего не меняет, цикл бы не кончился;
одно значение — `if v := m.get(k)`.

Изменение через `m[k]` создаёт отсутствующую запись с пустым значением типа, как `V{}`: `m[k].push(x)`, `m[k].field = v`, `f(*m[k])`, вложенное `m[a][b].push(x)` — как `m[k] += 1`. Для enum это может быть первый объявленный вариант, а не число 0. Создание такого значения должно быть разрешено в текущем пакете: закрытый конструктор нельзя обойти через отсутствующий ключ. Можно явно вставить готовое `m[k] = create_value()`. Чтение ключ не создаёт. Существующие ограничения заимствования действуют и при таком добавлении: пока идёт обход map или живёт вид на его элемент, вставка запрещена.

```k run
import "std:fmt"

struct Cell {
    x: int
    y: int
}

fun main() {
    chunks: map[ivec2, string]
    chunks[ivec2{1, 2}] = "лес"
    seen: map[Cell, int]
    seen[Cell{x: 1, y: 2}] += 1
    a := Cell{x: 1, y: 2}
    fmt.println("{chunks[ivec2{1, 2}]} {seen[a]} {a == Cell{x: 1, y: 2}}")
}
```

### soa list — поля по массивам

`soa list[T]` — тот же список, но каждое поле структуры лежит в своём массиве: все `life` подряд, все `pos` подряд. Цикл, который трогает одно поле, читает только его байты; это может помочь кэшу и векторизации. Результат зависит от набора полей и доступа к ним — сравнивайте на своей задаче.

```k run
import "std:fmt"

struct Particle {
    pos: vec2
    vel: vec2
    life: f32
}

struct World {
    particles: soa list[Particle]      // поле — так же
}

fun step(w: *World, dt: f32) {
    for p in *w.particles {            // p.vel — vel[i], p.pos — pos[i]: на месте
        p.vel.y -= 9.8 * dt
        p.pos += p.vel * dt
        p.life -= dt
    }
}

fun main() {
    w: World
    for i in 0..4 {
        w.particles.push({pos: {f32(i), 0}, vel: {1, 3}, life: f32(i)})
    }
    step(*w, 0.5)
    w.particles[0].life = 10           // поле элемента — его место в массиве
    gone := w.particles.swap_remove(1)
    fmt.println("{w.particles.len} {w.particles[0].pos.y:.2} {gone.life}")
}
```

- Всё как у `list`: `push pop remove swap_remove clear get len clone take`, `for p in`, `for i, *p in`, `xs[i]`, json.
- Элемент — не одно место в памяти: `*ps[i]` в процедуру, `if v := *ps.get(i)` и части `ps[a..b]` — ошибка; меняйте поля (`ps[i].x = ...`) или передайте список и номер.
- Поля структуры — без своей памяти: числа, `bool`, векторы, перечисления, массивы. Со строкой или списком внутри — обычный `list[T]`.

### aosoa — поля блоками

`aosoa[16] list[T]` группирует элементы по 16: внутри каждого блока у полей
отдельные массивы. Следующий блок содержит следующую группу элементов.
Параметр блока — постоянная степень двойки от 1 до 1024. Это другой способ хранения,
а не обещание ускорения; измеряйте вместе с обычным `list` и `soa list`.

```k run
import "std:fmt"

struct Particle {
    x, velocity: f32
}

fun main() {
    particles: aosoa[16] list[Particle]
    particles.reserve(100)
    particles.push({x: 1, velocity: 2})
    for p in *particles {
        p.x += p.velocity * 0.5
    }
    fmt.println("{particles[0].x}")
}
```

Индекс, `push`, `reserve`, `remove`, `clone`, JSON и обычный `for` работают
как у списка. Ограничения на собственную память полей, адрес элемента и
срезы такие же, как у `soa list`; ёмкость округляется до целых блоков.

### pool и handle

Для сущностей игры: враги, пули, частицы. `handle[T]` — просто число (место и поколение), храните где угодно. Удалённый элемент по старой ручке не найдётся, даже когда его место занял новый.

```k run
import "std:fmt"

struct Enemy {
    hp: int
}

fun main() {
    enemies: pool[Enemy]
    a := enemies.add({hp: 10})
    b := enemies.add({hp: 20})
    if e := *enemies.get(a) { // e — сам элемент
        e.hp -= 3
    }
    enemies[b].hp += 1
    enemies.remove(a)
    c := enemies.add({hp: 99})              // занял место a
    fmt.println("{enemies.has(a)} {enemies.has(c)} {enemies.len}")
    for h, e in *enemies {
        fmt.print("{e.hp} ")
    }
    fmt.println("")
}
```

**Ожидается паника при запуске**

```k panic
struct Enemy {
    hp: int
}

fun main() {
    p: pool[Enemy]
    h := p.add({hp: 1})
    p.remove(h)
    p[h].hp = 5
}
```

В обходе `for h, e in *p` можно удалить **текущий** элемент через `p.remove(h)`:
пул не перемещает соседние элементы. После удаления читать или менять `e` нельзя;
обычно сразу делают `continue`. Добавление, очистка, удаление другой ручки и
удаление при втором вложенном обходе того же пула запрещены.

```k run
import "std:fmt"

struct Enemy {
    hp: int
}

fun main() {
    p: pool[Enemy]
    p.add({hp: 0})
    p.add({hp: 10})
    for h, e in *p {
        if e.hp <= 0 {
            p.remove(h)
            continue
        }
        e.hp -= 1
    }
    fmt.println(p.len)
}
```

### box

`box[T]` — значение в отдельной памяти, один хозяин. Нужен, когда тип содержит сам себя: дерево выражений, сцена.

```k run
import "std:fmt"

struct Num {
    v: int
}

struct Bin {
    op: u8
    lhs: box[Expr]
    rhs: box[Expr]
}

union Expr {
    Num
    Bin
}

fun eval(e: &Expr) -> int {
    switch v in e {
    case Num:
        return v.v
    case Bin:
        a := eval(v.lhs)
        b := eval(v.rhs)
        return v.op == '+' ? a + b : a * b
    }
}

fun main() {
    e: Expr = Bin{op: '*', lhs: box(Num{v: 6}), rhs: box(Bin{op: '+', lhs: box(Num{v: 3}), rhs: box(Num{v: 4})})}
    fmt.println("{eval(&e)}")
}
```

### Правила: коллекции

#### [] — когда уверены, что элемент есть; не уверены — get
**Ожидается паника при запуске**

```k panic
import "std:fmt"

fun main() {
    hp: list[int] = {30, 10}
    i := 5
    fmt.println("{hp[i]}")
}
```
```k run
import "std:fmt"

fun main() {
    hp: list[int] = {30, 10}
    i := 5
    x := hp.get(i) or 0
    if v := hp.get(1) {
        fmt.println("второй: {v}")
    }
    fmt.println("{x}")
}
```

#### Нет ключа в map — [] паникует; get, has или += от нуля
**Ожидается паника при запуске**

```k panic
import "std:fmt"

fun main() {
    prices: map[string, int]
    prices["меч"] = 120
    fmt.println("{prices["лук"]}")
}
```
```k run
import "std:fmt"

fun main() {
    prices: map[string, int]
    prices["меч"] = 120
    bow := prices.get("лук") or 0
    if prices.has("меч") {
        fmt.println("меч есть")
    }
    sold: map[string, int]
    sold["лук"] += 1
    fmt.println("{bow} {sold["лук"]}")
}
```

#### get возвращает Copy-значение или строковый вид; владеющий элемент читают через if v := &
**Ожидается ошибка компиляции**

```k error
fun main() {
    groups: list[list[int]] = {{1, 2}}
    first := groups.get(0) or {}
}
```
```k run
import "std:fmt"

fun main() {
    names: list[string] = {"лис", "волк"}
    first := names.get(0) or "никто"            // строковый вид
    if n := names.get(1) {
        fmt.println("{first}, второй: {n}")
    }
    mine := names[1].clone()
    mine.push("ица")
    fmt.println("{mine} {names[1]}")
}
```

#### Поменять элемент на месте — if v := *...get(...)
**Ожидается ошибка компиляции**

```k error
fun main() {
    stock: map[string, list[int]]
    stock["лук"] = {1, 2}
    if s := &stock.get("лук") {
        s.push(3)
    }
}
```
```k run
import "std:fmt"

fun main() {
    stock: map[string, list[int]]
    stock["лук"] = {1, 2}
    if s := *stock.get("лук") {
        s.push(3)
    }
    fmt.println("{stock["лук"].len}")
}
```

#### Пока v смотрит на элемент, сам контейнер не меняют: элементы могли бы переехать
```k run
import "std:fmt"

fun main() {
    names: list[string] = {"лис"}
    if n := (names.get(0)).clone() {
        names.push("ёж")
        fmt.println(n)
    }
}
```
```k run
import "std:fmt"

fun main() {
    names: list[string] = {"лис"}
    found := false
    if n := names.get(0) {
        found = n == "лис"
    }
    if found {
        names.push("ёж")
    }
    fmt.println("{names.len}")
}
```
