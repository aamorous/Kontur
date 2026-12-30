## Управление

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#control)

### if

```k run
import "std:fmt"

fun main() {
    hp := 15
    if hp <= 0 {
        fmt.println("конец")
    } else if hp < 20 {
        fmt.println("мало: {hp}")
    } else {
        fmt.println("хорошо")
    }
    kind := hp > 10 ? "живой" : "почти"     // ?: — выражение
    fmt.println("{kind}")
}
```

Условие — только `bool`: `if n { }` с числом — ошибка. `if x := opt { }` — войти, только если значение есть (см. «T?»).

### for

Один `for` на всё: условие, диапазон, список, массив, `map`, перечисление, канал, вызов итератора.

```k run
import "std:fmt"

enum Dir {
    Up
    Down
}

fun main() {
    for i in 0..3 { // 0 1 2
        fmt.print("{i} ")
    }
    for i in 0..=3 { // 0 1 2 3
        fmt.print("{i} ")
    }
    fmt.println("")
    names: list[string] = {"лис", "волк"}
    for n in &names {
        fmt.print("{n} ")
    }
    for i, n in &names { // номер и элемент
        fmt.print("{i}:{n} ")
    }
    fmt.println("")
    nums: list[int] = {1, 2, 3}
    for x in *nums { // изменяет элемент
        x *= 10
    }
    for d in &Dir {
        fmt.print("{d} ")
    }
    fmt.println("{nums[2]}")
    n := 0
    for n < 3 { // как while
        n += 1
    }
    for {                                        // бесконечный
        n += 1
        if n == 10 {
            break
        }
    }
    fmt.println("{n}")
}
```

- `for x in &nums` читает элементы; структуры больше 32 байт читаются через указатель без копии (размер учитывает выравнивание полей). Это относится к спискам, массивам, map, pool и `parallel for`. Переменная остаётся только для чтения; `for x in *nums` меняет элементы. У `soa list` поля хранятся отдельно, а итератор-вызов возвращает своё значение каждого круга.
- `for i, x in ...` — первое имя: в списке и массиве номер элемента, в `map` ключ (`for k, v in &m`), в строке — байт, с которого начинается буква (в «ёж» `ж` — на байте 2), у вызова итератора — номер круга.
- Для изменения элемента: `for x in *items` или `for i, x in *items`.
- В цикле режим относится ко всей коллекции. Индекс всегда читается по значению.
- `for x in items` забирает владеющий список. На каждом шаге элемент переходит в `x`. При выходе через `break`, `return` или `?` оставшиеся элементы освобождаются.
- По тому, что обходит цикл, его не меняют: `push` мог бы переложить элементы.

`a..=b` включает последнее значение и заканчивается после него, в том числе на
максимуме типа. `continue` сохраняет это правило; при `a > b` итераций нет.
Границы `a` и `b` вычисляются один раз перед циклом, слева направо: сначала
сохраняется значение `a`, затем вычисляется и сохраняется `b`.

```k run
import "std:fmt"

fun main() {
    last: u8 = 255
    for i in last..=last {
        fmt.println(i) // ровно одна итерация
        continue
    }
}
```

**Ожидается ошибка компиляции**

```k error
fun main() {
    nums: list[int] = {1, 2}
    for x in &nums {
        nums.push(x)
    }
}
```

### Итераторы: for x in it.next()

Вызов, который даёт `T?`, справа от `in` делается **каждый круг**, пока не вернёт `none`:
`for x in it.next()`. `x` — своё значение круга (отпускается в его конце); `for i, x in ...` —
ещё и номер круга. Итератор — просто тип и процедура к нему: ни интерфейса, ни особого имени —
что зовётся, видно в самом цикле, и обходов у типа может быть сколько угодно
(`it.words()`, `it.lines()`). Итератор лежит в переменной: вызов меняет его, а временное
значение было бы каждый круг новым.

```k run
import "std:fmt"

struct Count {
    at: int
    to: int
}

fun next(c: *Count) -> int? {
    if c.at >= c.to {
        return none
    }
    c.at += 1
    return c.at - 1
}

fun main() {
    five: Count = {at: 5, to: 8}
    for i, x in next(*five) {
        fmt.print("{i}:{x} ")                    // 0:5 1:6 2:7
    }
    c: Count = {at: 0, to: 10}
    for x in next(*c) {
        if x == 3 {
            break
        }
    }
    fmt.println("дальше с {c.at}")              // c — тот же, с того места: 4
}
```

`for x in &c` у такого типа — ошибка с подсказкой: «Count — итератор: обход вызовом, он делается
каждый круг — for x in c.next()».

`std:strings` даёт итераторы по кускам строки — прямо в ней, без списка и без копий:
`strings.each_line(s)`, `each_field(s)`, `each_split(s, sep)`. Где остановились, помнит маленькая
структура (`strings.Lines`): `for` заводит её сам. `strings.lines(s)` (и `fields`,
`split`) — всегда список. Пока идёт цикл по кускам `s`, сама `s` не меняется (скажет
компилятор). Свой такой итератор пишется так же ([ниже](https://aamorous.github.io/Kontur/ru.html#own-iterator)); так же устроен
`regex.each(r, text)` у [regex](https://aamorous.github.io/Kontur/ru.html#std-regex). Редактор пишет у вызова в заголовке `for` серым
«↻ каждый круг», а у `i` в `for i, x` — что это: номер, ключ, байт или круг.

Для ручного вызова итератора его состояние создают через `strings.empty_lines()`,
`strings.empty_fields()` или `strings.empty_splits()`, а не через закрытые поля структуры.

```k run
import "std:fmt"
import "std:strings"

fun main() {
    csv := "лис;3\nволк;5\n"
    total := 0
    for line in strings.each_line(csv) {
        for i, part in strings.each_split(line, ";") {
            if i == 1 {
                total += strings.parse_int(part) or 0
            }
        }
    }
    fmt.println("{total}")                        // 8
}
```

### Метки: break outer

Метка перед `for` — его имя: `break имя` выходит из него, `continue имя` начинает его
следующий круг, сколько бы циклов ни было внутри. Что открыто во внутренних циклах,
освобождается и при таком выходе; `defer` выполняются.

```k run
import "std:fmt"

fun main() {
    grid: list[list[int]] = {{1, 2, 3}, {4, -5, 6}, {7, 8, 9}}
    at := -1
    rows: for r in 0..grid.len {
        for c in 0..grid[r].len {
            if grid[r][c] < 0 {
                at = r * 10 + c
                break rows                    // из обоих циклов сразу
            }
        }
    }
    fmt.println("отрицательное на {at}")
    good := 0
    lines: for row in &grid {
        for x in &row {
            if x < 0 {
                continue lines                // строку — целиком мимо
            }
        }
        good += 1
    }
    fmt.println("строк без отрицательных: {good}")
}
```

- `x or break имя`, `x or continue имя` — то же из `or`.
- Метка — только у `for`; у вложенного цикла — своя, не та же, что снаружи.

**Ожидается ошибка компиляции**

```k error
fun main() {
    for i in 0..3 {
        break rows
    }
}
```

### switch

Без проваливания: каждая ветка кончается сама. Несколько значений — через запятую. По числу, строке, `bool`, перечислению, `union`.

```k run
import "std:fmt"

enum Dir {
    Up
    Down
    Left
    Right
}

fun name(d: &Dir) -> &string = switch d {
case Up, Down: "вертикаль"
case Left, Right: "горизонталь"
}

fun main() {
    fmt.println("{name(Dir.Left)}")
    cmd := "go"
    switch cmd {
    case "start", "go":
        fmt.println("поехали")
    default:
        fmt.println("?")
    }
    d := Dir.Up
    part switch d {            // не все значения — нарочно
    case Up:
        fmt.println("вверх")
    }
}
```

`switch` по перечислению и по `union` называет все значения — или есть `default`. Новое значение в `enum` не пройдёт мимо незамеченным: компилятор покажет каждый `switch`, где его нет. Не все нарочно — `part switch`.

Такой `switch`, где каждая ветка выходит (`return`, паника), — сам выход: `return` после него не нужен. Union всегда содержит выбранный вариант; отсутствие значения выражается через `Event?` и `none`.

`switch` также является выражением: `color := switch status { ... }`,
`return switch status { ... }` или `fun name(...) -> &string = switch status { ... }`.
После двоеточия в каждой ветке находится одно выражение. Значение условия
вычисляется один раз, затем выполняется только выбранная ветка. Выражения
меток `case` проверяются по порядку до первого совпадения.

Разбор должен быть полным: у `enum` и `union` перечислены все варианты или
есть `default`; у `bool` названы `true` и `false` или есть `default`; у чисел
и строк `default` обязателен. `part switch` остаётся только оператором.
Ветки должны давать совместимые типы; ожидаемый тип присваивания, аргумента
или результата функции передаётся всем веткам. Владение, `&`, `.take()`
и выход через `?` действуют как в обычных выражениях. Для `result` и `union`
сохраняется запись `switch value in expression` с именем payload внутри ветки.

В `case` по целому разрешены диапазоны: `0..10` не включает 10, `10..=20`
включает 20. Их можно перечислять через запятую вместе с отдельными значениями.
Пустой постоянный диапазон — ошибка; при пересечении выполняется первая
подходящая ветка. Для строк и enum диапазоны не применяются.

```k run
import "std:fmt"

fun main() {
    n := 10
    switch n {
    case 0..10:
        fmt.println("меньше десяти")
    case 10..=20, 100:
        fmt.println("десять–двадцать или сто")
    default:
        fmt.println("другое")
    }
}
```

```k run
import "std:fmt"

struct Circle {
    r: f32
}

struct Rect {
    w: f32
    h: f32
}

union Shape {
    Circle
    Rect
}

fun area(s: &Shape) -> f32 {
    switch v in s {
    case Circle:
        return 3 * v.r * v.r
    case Rect:
        return v.w * v.h
    }
}

fun main() {
    fmt.println("{area(Circle{r: 1})} {area(Rect{w: 2, h: 3})}")
}
```

**Ожидается ошибка компиляции**

```k error
enum Dir {
    Up
    Down
    Left
}

fun main() {
    d := Dir.Up
    switch d {
    case Up:
    case Down:
    }
}
```

### defer

`defer` выполняется на выходе из блока — на любом: в конце, в `return`, `break`, `continue`. Несколько — в обратном порядке.
Действие читает значения, которые хранятся в переменных при выходе. Если оно
передаёт владение, перемещение происходит тогда же; до этого значение доступно
обычному коду. Проверка заимствований учитывает и порядок отложенных действий.

```k run
import "std:fmt"

fun work(fail: bool) {
    fmt.println("открыл")
    defer fmt.println("закрыл")
    if fail {
        return
    }
    fmt.println("работаю")
}

fun main() {
    work(false)
    work(true)
}
```

`errdefer` — то же, но только когда процедура выходит с ошибкой: через
самостоятельный `fail ...`, `?` или возврат уже готового результата с ошибкой.
При удаче, в конце блока и в `break` — нет. Так откатывают начатое: временный файл, половину записи.
Ошибку, полученную внутри `errdefer`, тоже нужно проверить, передать или явно
отбросить через `_ =`. Если проверка внешней ошибки есть только в `errdefer`,
успешный путь всё равно должен обработать её отдельно. Отложенные проверки
учитывают обратный порядок действий и возвращаемый ошибочный вариант.

```k run
import "std:fmt"

fun save(log: *list[string], success: bool) -> void or string {
    log.push("пишу")
    errdefer log.push("стёр половину")      // только при ошибке
    defer log.push("закрыл")                // всегда
    if !success {
        return fail "диск полон"
    }
    return ok
}

fun main() {
    log: list[string]
    _ = save(*log, true)
    _ = save(*log, false)
    for l in &log {
        fmt.println(l)
    }
}
```

### Правила: управление

#### Условие — только bool: число сравнивают явно
**Ожидается ошибка компиляции**

```k error
fun main() {
    lives := 3
    if lives {
    }
}
```
```k run
import "std:fmt"

fun main() {
    lives := 3
    if lives > 0 {
        fmt.println("ещё жив")
    }
}
```

#### switch по перечислению называет все значения — или пишется part switch
**Ожидается ошибка компиляции**

```k error
enum Dir {
    Up
    Down
    Left
}

fun main() {
    d := Dir.Up
    switch d {
    case Up:
    case Down:
    }
}
```
```k run
import "std:fmt"

enum Dir {
    Up
    Down
    Left
}

fun main() {
    d := Dir.Left
    switch d {
    case Up, Down:
        fmt.println("вертикаль")
    case Left:
        fmt.println("влево")
    }
    part switch d {
    case Left:
        fmt.println("только это и нужно")
    }
}
```

#### По словарю идут с двумя именами: ключ и значение
**Ожидается ошибка компиляции**

```k error
fun main() {
    counts: map[string, int]
    counts["лес"] = 2
    for v in &counts {
    }
}
```
```k run
import "std:fmt"

fun main() {
    counts: map[string, int]
    counts["лес"] = 2
    counts["река"] = 1
    for k, v in &counts {
        fmt.println("{k}: {v}")
    }
}
```

#### Пока по списку идёт цикл, в него не добавляют — собирают отдельно и добавляют после
**Ожидается ошибка компиляции**

```k error
fun main() {
    nums: list[int] = {1, 2, 3}
    for x in &nums {
        nums.push(x * 10)
    }
}
```
```k run
import "std:fmt"

fun main() {
    nums: list[int] = {1, 2, 3}
    more: list[int]
    for x in &nums {
        more.push(x * 10)
    }
    for x in &more {
        nums.push(x)
    }
    fmt.println("{nums.len}")
}
```

#### Менять элемент в цикле — через &
**Ожидается ошибка компиляции**

```k error
fun main() {
    hp: list[int] = {10, 20}
    for x in &hp {
        x -= 1
    }
}
```
```k run
import "std:fmt"

fun main() {
    hp: list[int] = {10, 20}
    for x in *hp {
        x -= 1
    }
    fmt.println("{hp[0]} {hp[1]}")
}
```
