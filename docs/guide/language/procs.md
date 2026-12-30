## Процедуры

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#procs)

`fun имя(параметры) -> результат`. Результатов может быть несколько — без скобок.

```k run
import "std:fmt"

fun div_mod(a: int, b: int) -> int, int {
    return a / b, a % b
}

fun hello(name: &string, times: int = 1) {
    for _ in 0..times {
        fmt.print("привет, {name}! ")
    }
    fmt.println("")
}

fun main() {
    q, r := div_mod(17, 5)
    fmt.println("17 = 5 * {q} + {r}")
    hello("Лис")
    hello("Волк", times: 2)               // по имени
}
```

### Проверка результата при сборке

```kontur
#verify
    out: result <= a && result <= b
    out: result == a || result == b
fun minimum(a, b: int) -> int = a < b ? a : b
```

Для отмеченной функции нативная релизная сборка проверяет результат
по исходному коду, оптимизированному MIR и инструкциям готового файла.
Допустимые входы можно ограничить строками `in:`. Область поддержки,
требования к сборке и отдельная команда описаны в [руководстве по
`kontur verify`](https://aamorous.github.io/Kontur/toolchain/VERIFY.html).

### Явный возврат и короткое тело функции <!-- {#implicit-return} -->

В теле `{ ... }` значение возвращают через `return`, в том числе в последней
строке. Если всё тело состоит из одного выражения, можно записать его после
`=`. Тип результата задаётся в сигнатуре. У функции без результата после
`=` можно поставить вызов, который возвращает `void`.

```k run
import "std:fmt"

struct Point {
    x, y: int
}

fun point(x, y: int) -> Point {
    return Point{x: x, y: y}
}

fun twice(x: int) -> int = x * 2

fun checked(x: int) -> int or string {
    if x < 0 {
        return fail "число меньше нуля"
    }
    return ok twice(x)
}

fun forward(x: int) -> int or string = checked(x)

fun main() {
    p := point(3, 5)
    assert(p.x == 3 && p.y == 5)
    assert(twice(4) == 8)
    fmt.println("точка ({p.x}, {p.y})")

    inputs: int[2] = {3, -1}
    for x in &inputs {
        switch value in forward(x) {
        case ok:
            assert(value == 6)
            fmt.println("успех: {value}")
        case fail:
            assert(value == "число меньше нуля")
            fmt.println("ошибка: {value}")
        }
    }
}
```

В фабрике имя типа рядом с полями показывает, какое значение создаётся.
Если тип уже указан слева, достаточно `p: Point = {x: 1, y: 2}`. Фигурные
скобки в позиции команды открывают блок. В выражении, например после
`return` или `=`, они могут быть литералом с ожидаемым типом.

У функции `-> int or string` можно вернуть готовый результат через
`return checked(x)`. Чтобы вернуть число в успешной ветви, пишут
`return ok x`. Чтобы передать исходную ошибку из другого вызова, добавляют
суффикс `?`. Примеры с обработкой ошибок есть в разделе [«Результат»](https://aamorous.github.io/Kontur/ru.html#errors).

Компилятор требует результат на каждом пути. В примере при `x <= 0`
выполнение доходит до закрывающей скобки функции.

**Ожидается ошибка компиляции**

```k error
fun sign(x: int) -> int {
    if x > 0 {
        return 1
    }
}

fun main() {
    _ = sign(1)
}
```

Для переноса старого файла или каталога используйте `kontur migrate-returns путь`.
Флаг `--check` покажет файлы, которым нужен перенос. Для кода в разных ветках
`when` повторите команду с соответствующими `--os`, `--arch` и `-D`.

### Параметры

| пишется | что значит | на месте вызова |
|---|---|---|
| `x: T` | Copy копируется, владелец передаётся | `f(x)` |
| `x: *T` | изменение на месте | `f(*x)` |
| `x: &T` | заимствование для чтения | `f(&x)` |
| `nums: ..T` | сколько угодно аргументов (последний параметр) | `f(1, 2, 3)`, `f(..list)` |
| `a, b: T` | несколько одного типа | |
| `x: int = 5` | значение по умолчанию | `f()` или `f(x: 7)` |

Если аргумент — именованный владелец, для чтения пишите `&`. Готовое заимствование, временное выражение и значение Copy можно передать читающему параметру напрямую. Метод получает свой объект автоматически.
В локальных переменных действуют те же обозначения. `a := &items` читает, `b := *items` даёт доступ для изменения, `c := items` передаёт владение списком. Чтобы сохранить отдельный список, используйте `items.clone()`.

```k run
import "std:fmt"

struct Bag {
    items: list[string]
}

fun count(b: &Bag) -> int {                  // читает
    return b.items.len
}

fun add(b: *Bag, x: &string) {               // меняет
    b.items.push((x).clone())
}

fun keep(values: list[int]) -> int {        // забирает
    return values.len
}

fun sum(values: ..int) -> int {
    t := 0
    for x in &values {
        t += x
    }
    return t
}

fun main() {
    b: Bag
    add(*b, "меч")
    add(*b, "щит")
    nums: list[int] = {4, 5, 6}
    fmt.println("{count(&b)} {keep(nums)} {sum(1, 2, 3)} {sum()}")
    more: list[int] = {10, 20}
    fmt.println("{sum(..more)}")
}
```

Забыть `*` нельзя — компилятор скажет, где:

**Ожидается ошибка компиляции**

```k error
fun clear_all(nums: *list[int]) {
    nums.clear()
}

fun main() {
    nums: list[int] = {1}
    clear_all(nums)
}
```

Параметр только для чтения не меняют:

**Ожидается ошибка компиляции**

```k error
struct Box {
    items: list[int]
}

fun fill(b: &Box) {
    b.items.push(1)
}

fun main() {
    b: Box
    fill(&b)
}
```

### Вызов через точку и одно имя для разных типов

Обычную процедуру можно вызвать по имени или через точку (UFCS). В записи `r.area()` значение `r` становится первым аргументом. Для изменяемого параметра `r.grow(2)` означает `grow(*r, 2)`. Компилятор проверяет доступ на запись и пересечение аргументов в обеих формах. Тип первого параметра позволяет выбрать одну из нескольких одноимённых процедур.

```k run
import "std:fmt"

struct Rect {
    w, h: f64
}

struct Circle {
    r: f64
}

fun area(r: &Rect) -> f64 {
    return r.w * r.h
}

fun area(c: &Circle) -> f64 {
    return 3.14159 * c.r * c.r
}

fun grow(r: *Rect, k: f64) {
    r.w *= k
    r.h *= k
}

fun main() {
    r := Rect{w: 2, h: 3}
    r.grow(2)
    c := Circle{r: 1}
    fmt.println("{r.area()} {area(c):.2}")
}
```

### Лямбды и списки

В выражении `p -> p >= 10` слева стоит имя одного элемента, справа — условие.
Имя можно поменять на `points` или любое другое допустимое имя. Тип параметра
компилятор берёт из списка. Для списка целых чисел `p` имеет тип `int`.

```k run id=lambda-start
import "std:fmt"

fun main() {
    xp: list[int] = {5, 10, 20}
    top := xp
        .where(p -> p >= 10)
        .map(p -> p * 2)
    fmt.println(top.sum(p -> p))
}
```

`where` оставляет 10 и 20. `map` удваивает каждое число, а `sum` складывает
20 и 40. Программа напечатает `60`. Поменяйте порог в `where` с 10 на 15
и запустите ещё раз. Останется одно число, получится `40`.

### Цепочки и лямбды

В `p -> p.score` имя параметра выбираете вы. Его тип и доступ выводятся из сигнатуры вызываемой процедуры. Для двух параметров есть запись `(a, b) -> a < b`. Фигурные скобки нужны для нескольких действий. В теле с результатом напишите `return`.

```k run
import "std:fmt"

struct Player {
    score: int
}

fun bonus(p: *Player, amount: int) {
    p.score += amount
}

fun main() {
    players: list[Player] = {{score: 7}, {score: 10}, {score: 20}}
    players[0].bonus(1)
    minimum := 10
    scores := players
        .where(p -> p.score >= minimum)
        .map(p -> p.score * 2)
    fmt.println("{scores[0]} {scores[1]}")
}
```

Лямбда в аргументе может читать локальную переменную, как `minimum` в примере. Она действует до конца синхронного вызова. Сохранение такой лямбды, передача другой задаче и изменение захваченного значения запрещены. Лямбду без захватов можно сохранить в переменную с типом `fun(...)`.

### Лямбда с несколькими действиями

У лямбды с блоком можно завести локальные переменные, проверить условие
и явно вернуть результат. Внешнюю переменную `bonus` здесь только читают.
Проверьте, что произойдёт с числами, если увеличить премию с 3 до 8.

```k run id=lambda-block
import "std:fmt"

fun main() {
    scores: list[int] = {4, 9}
    bonus := 3
    result := scores.map(n -> {
        total := n + bonus
        if total > 10 {
            return 10
        }
        return total
    })
    for n in &result {
        fmt.println(n)
    }
}
```

### Два параметра лямбды

Если параметров несколько, заключите их в скобки. Лямбду без захватов
можно сохранить в переменную с указанным типом. Замените `>` на `<`,
чтобы поменять правило сравнения.

```k run id=lambda-pair
import "std:fmt"

fun main() {
    wins: fun(int, int) -> bool =
        (a, b) -> a > b
    fmt.println(wins(8, 5))
}
```

### Изменение элементов через each

`each` даёт изменяемый доступ к текущему элементу. `any` проверяет, подходит
ли хотя бы один элемент, а `all` — подходят ли все. Первая проверка в примере
даёт `true`, вторая — `false`.

```k run id=lambda-each
import "std:fmt"

struct Player {
    coins: int
}

fun main() {
    team: list[Player] = {
        {coins: 4}, {coins: 9}
    }
    bonus := 2
    team.each(p -> p.coins += bonus)
    up := team.any(p -> p.coins > 8)
    all := team.all(p -> p.coins > 8)
    fmt.println("{up} {all}")
}
```

### Фильтр на месте

Чтобы изменить сам `xp`, вызовите `retain`. Он оставляет элементы, для
которых условие вернуло `true`, и сохраняет их порядок. В этом примере
`5` выбывает, а `each` удваивает оставшиеся `10` и `20`.

```k run id=lambda-retain
import "std:fmt"

fun main() {
    xp: list[int] = {5, 10, 20}
    xp
        .retain(p -> p >= 10)
        .each(p -> p *= 2)
    fmt.println(xp)
}
```

Программа напечатает `[20, 40]`. Если убрать строку с `each`, останется
`[10, 20]`. Оба вызова меняют список на месте и ничего не возвращают.
Чтобы сохранить исходный список, запишите результат `where` и `map`
в новую переменную, как в [первом примере](https://aamorous.github.io/Kontur/ru.html#lambda-start).

В цепочке `retain(…).each(…)` действие выполняется сразу после успешной
проверки элемента, до проверки следующего. Если нужны сначала все проверки,
а потом все изменения, напишите два отдельных вызова на `xp`.

Для `retain` нужен целый изменяемый `list[T]` с обычной раскладкой.
Фильтр использует тот же буфер и сохраняет `cap`. Поскольку длина может
измениться, закончите работу со срезами до вызова фильтра.

### Ошибка захвата в лямбде

Попробуйте проверить эту программу. Компилятор укажет на попытку изменить
внешнюю переменную `total`. Для подсчёта суммы замените три последние
строки тела `main` на `total := items.sum(x -> x)` и `fmt.println(total)`.
После исправления проверка пройдёт.

**Ожидается ошибка компиляции**

```k error id=lambda-capture
import "std:fmt"

fun main() {
    items: list[int] = {1, 2, 3}
    total := 0
    items.each(x -> total += x)
    fmt.println(total)
}
```

### Своя цепочка вызовов через точку

В записи `start.twice(f)` значение `start` становится первым аргументом
`twice(start, f)`. Этот способ вызова называют UFCS. Результат можно сразу
передать следующей процедуре. Здесь из 5 получится 20, затем 23.

```k run id=ufcs-chain
import "std:fmt"

fun twice(n: int, step: (int) -> int) -> int {
    first := step(n)
    return step(first)
}

fun add(n: int, delta: int) -> int {
    return n + delta
}

fun main() {
    start := 5
    value := start
        .twice(x -> x * 2)
        .add(3)
    fmt.println(value)
}
```

### Процедуры как значения

Имя типа помогает не повторять длинную сигнатуру. Псевдоним сохраняет
те же параметры, результат и правила заимствования.

```k run id=function-type-alias
import "std:fmt"

type Action = (int) -> int

fun twice(n: int, step: Action) -> int {
    first := step(n)
    return step(first)
}

fun main() {
    bonus := 3
    result := 5
        .twice(n -> n + bonus)
    fmt.println(result)
}
```

Тип функции можно записать как `(int) -> int`. Его именуют через `type Action = (int) -> int` и затем используют как `step: Action`. Полная запись `fun(int) -> int` также принимается. Другие примеры — `fun(*Enemy)`, `fun()`. Обычные несколько результатов пишут через запятую: `on_load: fun(&string) -> Level, int`. Результат с ошибкой — `fun(&string) -> Level or string`; несколько успешных значений с ошибкой — `fun(&string) -> (Level, int) or string`. Именованный следующий параметр отделяет результаты колбэка: `fun run(cb: fun(&string) -> int or string, x: int)`. Вложенный тип функции при неоднозначной запятой группируется целиком: `fun(&(fun() -> int), &string) -> int or string`. Значение — имя процедуры или `fun(...) { }` прямо в выражении. Это не замыкание: такая процедура видит свои параметры и глобальные, а не переменные вокруг, и памяти не держит.

То, с чем ей работать, дают параметром — тип говорит, что именно: `on_click: fun(*Game)`, и кнопку зовут `b.on_click(*game)`. Так видно, что процедура меняет, и ничего не нужно держать в памяти вместе с ней.

Создание или сохранение значения процедуры не вызывает её. Для проверки
заимствований и потоков компилятор отслеживает, какие процедуры действительно
могут вызываться через переданный callback. Постороннее значение того же типа
не добавляет эффект известному вызову, включая `thread run(noop)`.
Если источник неизвестен, проверка остаётся консервативной. Источники одного
параметра из нескольких вызовов могут объединяться.

```k run
import "std:fmt"
import "std:sort"

struct Button {
    text: string
    on_click: fun()
}

fun start() {
    fmt.println("старт!")
}

fun twice(x: int) -> int {
    return x * 2
}

fun main() {
    b: Button = {text: "Старт", on_click: start}
    b.on_click()
    ops: list[fun(int) -> int]
    ops.push(twice)
    ops.push(fun(x: int) -> int {
        return -x
    })
    for op in &ops {
        fmt.print("{op(5)} ")
    }
    fmt.println("")
    hp: list[int] = {30, 10, 20}
    sort.by(*hp, fun(a: int, b: int) -> bool {
        return a > b
    })
    fmt.println("{hp[0]} {hp[1]} {hp[2]}")
}
```

Пустое значение (поле, которому ничего не дали) вызвать нельзя — паника, а не прыжок в никуда.

Правилу сортировки нужны данные со стороны (где герой, к чему ближе) — их дают третьим: `sort.with(*enemies, hero.pos, fun(a: &Enemy, b: &Enemy, at: &vec2) bool { ... })`.

```k run
import "std:fmt"
import "std:math"
import "std:sort"

struct Enemy {
    name: string
    pos: vec2
}

fun main() {
    hero := vec2{0, 0}
    es: list[Enemy] = {{name: "волк", pos: {5, 0}}, {name: "лис", pos: {1, 1}}, {name: "ёж", pos: {0, 3}}}
    sort.with(*es, hero, fun(a: &Enemy, b: &Enemy, at: &vec2) -> bool {
        return math.distance(a.pos, at) < math.distance(b.pos, at)
    })
    for e in &es {
        fmt.print("{e.name} ")
    }
    fmt.println("")
}
```

### Правила: процедуры

#### Параметр &T разрешает чтение, *T разрешает изменение
**Ожидается ошибка компиляции**

```k error
fun heal(hp: &int) {
    hp += 10
}

fun main() {
    hp := 5
    heal(hp)
}
```
```k run
import "std:fmt"

fun heal(hp: *int) {
    hp += 10
}

fun main() {
    hp := 5
    heal(*hp)
    fmt.println("{hp}")
}
```

#### & пишут и при вызове: так на месте вызова видно, что значение поменяется
**Ожидается ошибка компиляции**

```k error
fun clear_all(nums: *list[int]) {
    nums.clear()
}

fun main() {
    nums: list[int] = {1}
    clear_all(nums)
}
```
```k run
import "std:fmt"

fun clear_all(nums: *list[int]) {
    nums.clear()
}

fun main() {
    nums: list[int] = {1}
    clear_all(*nums)
    fmt.println("{nums.len}")
}
```

#### Процедура с результатом возвращает его на каждом пути
**Ожидается ошибка компиляции**

```k error
fun sign(x: int) -> int {
    if x > 0 {
        return 1
    } else if x < 0 {
        return -1
    }
}

fun main() {
    _ = sign(2)
}
```
```k run
import "std:fmt"

fun sign(x: int) -> int {
    if x > 0 {
        return 1
    } else if x < 0 {
        return -1
    }
    return 0
}

fun main() {
    fmt.println("{sign(2)} {sign(0)}")
}
```

#### Аргументов — столько, сколько параметров (или у параметра есть значение по умолчанию)
**Ожидается ошибка компиляции**

```k error
fun area(w: int, h: int) -> int {
    return w * h
}

fun main() {
    a := area(2)
}
```
```k run
import "std:fmt"

fun area(w: int, h: int = 1) -> int {
    return w * h
}

fun main() {
    fmt.println("{area(2, 3)} {area(2)} {area(w: 4, h: 5)}")
}
```
