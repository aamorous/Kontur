## Результат: успех или ошибка

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#errors)

`T or E` — одно значение с двумя вариантами: `ok value` содержит успешное
значение `T`, `fail error` — ошибку `E`. Ошибка — обычная строка, структура или
union. Специального `err`, конструктора `err(...)` и успешного `nil` нет.
Существуют либо успешные данные, либо ошибка; возвращать заглушку не требуется.

```k run
import "std:fmt"
import "std:strings"

fun parse_age(s: &string) -> int or string {
    if s.len == 0 {
        return fail "пустой возраст"
    }
    n := strings.parse_int(s)?
    if n < 0 {
        return fail "возраст {n} меньше нуля"
    }
    return ok n
}

fun main() {
    inputs: list[string] = {"42", "", "лис", "-3"}
    for s in &inputs {
        switch value in parse_age(s) {
        case ok:
            fmt.println("возраст {value}")
        case fail:
            fmt.println("ошибка: {value}")
        }
    }
}
```

Результат нужно разобрать, передать дальше или явно отбросить через `_ =`.
Имя `value` явно объявлено в заголовке `switch`: в успешной ветви это `int`,
в ошибочной — `string`. За пределами ветвей этого имени нет. `switch` проверяет обе ветви. Результат можно хранить целиком и разбирать
позже; переименование и `.clone()` сами по себе не считаются обработкой.
Обычные данные типа `E` не требуют проверки только потому, что используются
как ошибка: обязанность относится к `T or E`.

**Ожидается ошибка компиляции**

```k error
fun load() -> int or string {
    return fail "файл не найден"
}

fun main() {
    pending := load()
}
```

**Ожидается ошибка компиляции**

```k error
fun load() -> int or string {
    return ok 7
}

fun main() {
    switch value in load() {
    case ok:
        assert(value == 7)
    }
}
```

Конструктору нужен полный ожидаемый тип. В `return ok 7` его задаёт
сигнатура функции. В переменной тип можно указать слева. В примере ниже
`fail "занято"` создаёт значение, которое программа передаёт в другую
функцию для обработки.

```k run
import "std:fmt"

fun show(pending: int or string) {
    switch value in pending {
    case ok:
        fmt.println("Принято {value}")
    case fail:
        fmt.println("Отказ: {value}")
    }
}

fun main() {
    pending: int or string = fail "занято"
    fmt.println("Можно передать результат позже")
    show(pending)
    show(ok 7)
}
```

`pending := ok 7` без контекста не определяет тип ошибки. Имена `ok` и
`fail` — контекстные встроенные конструкторы: обычное локальное имя или функция
с таким именем их затеняет.

### Ошибка со своим типом <!-- {#typed-failure} -->

Перечисление удобно, когда вызывающему коду нужно различать причины.
Функция может вернуть одну из них через `return fail`. В ветке `case fail`
доступно само перечисление, поэтому вложенный `switch` проверяет все его варианты.

```k run
import "std:fmt"

struct Slot {
    number: int
}

enum SlotError {
    InvalidNumber
    Busy
}

fun reserve(number: int, busy: bool) -> Slot or SlotError {
    if number < 1 {
        return fail SlotError.InvalidNumber
    }
    if busy {
        return fail SlotError.Busy
    }
    return ok Slot{number: number}
}

fun show(number: int, busy: bool) {
    switch value in reserve(number, busy) {
    case ok:
        fmt.println("Заняли место {value.number}")
    case fail:
        switch value {
        case InvalidNumber:
            fmt.println("Номер места начинается с 1")
        case Busy:
            fmt.println("Место уже занято")
        }
    }
}

fun main() {
    show(5, false)
    show(5, true)
    show(0, false)
}
```

### Успех без данных <!-- {#void-success} -->

В функции с результатом `void or E` пишут `return ok`. Через `?` можно
проверить результат такой функции отдельной строкой. При ошибке выполнение
сразу выйдет из текущей функции, а при успехе перейдёт к следующей строке.

```k run
import "std:fmt"

fun check_access(allowed: bool) -> void or string {
    if !allowed {
        return fail "доступ закрыт"
    }
    return ok
}

fun load(allowed: bool) -> int or string {
    check_access(allowed)?
    return ok 42
}

fun main() {
    assert((load(true) or -1) == 42)
    assert((load(false) or -1) == -1)
    switch value in load(false) {
    case ok:
        assert(false)
    case fail:
        fmt.println(value)
    }
}
```

### Короткий возврат и запасной результат <!-- {#short-result-return} -->

Тело после `=` возвращает результат целиком. В примере деление выполняется
только при ненулевом делителе. Вызывающий код может взять запасное число.

```k run
fun divide(a, b: int) -> int or string = b == 0 ? fail "деление на ноль" : ok (a / b)

fun main() {
    assert((divide(8, 2) or -1) == 4)
    assert((divide(8, 0) or -1) == -1)
}
```

### Отсутствие значения и ошибка поиска <!-- {#optional-success} -->

Тип `User? or string` позволяет различить три исхода. Поиск может вернуть
пользователя, успешно закончиться без совпадения или сообщить об ошибке.
Вторая функция требует совпадение и превращает `none` в свою ошибку.

```k run
struct User {
    id: int
}

fun lookup(id: int) -> User? or string {
    if id < 1 {
        return fail "id должен быть положительным"
    }
    if id != 7 {
        return ok none
    }
    return ok User{id: id}
}

fun require_user(id: int) -> User or string {
    maybe := lookup(id)?
    user := maybe or return fail "пользователь не найден"
    return ok user
}

fun main() {
    assert((require_user(7) or User{}).id == 7)
    switch value in require_user(8) {
    case ok:
        assert(false)
    case fail:
        assert(value == "пользователь не найден")
    }
    switch value in require_user(0) {
    case ok:
        assert(false)
    case fail:
        assert(value == "id должен быть положительным")
    }
}
```

`or` в типах связывается справа: `A or B or C` означает `A or (B or C)`.
Optional `?` связывается раньше: `User? or string` — результат с optional-успехом,
а `(User or string)?` — optional самого результата. У `string or string` обе
ветви содержат строку, но метки `ok` и `fail` всё равно различают их.
При передаче результата действуют обычные Copy и перемещение; освобождается
и клонируется только активная ветвь. Встроенная `.clone()` доступна, только
если допустима для обоих типов `T` и `E`; наличие ресурса в одном из них
нельзя обойти, скопировав результат с другой активной ветвью.

Как и остальные результаты, значение обычной функции нельзя молча выбросить.
Исключения — `@discardable`, некоторые операции контейнеров и результаты
C-функций: их контракт прямо разрешает вызов без `_ =`.

**Ожидается ошибка компиляции**

```k error
fun twice(x: int) -> int {
    return x * 2
}

fun main() {
    twice(3)
}
```

### ? — передать ошибку; or — обработать на месте

`value := operation()?` передаёт ошибку вызывающей функции, иначе
извлекает успех. Вызывающая функция должна возвращать `U or E` с подходящим
типом ошибки; тип успешного значения `U` может отличаться.
`void or E` допускает `return ok` или `return fail error`.
`main() -> void or string` при неудаче печатает строку ошибки
и завершает программу с кодом 1.

`?` — оператор, а не тип: у `operation()` тип `T or E`, у `operation()?` —
`T`. Сигнатура текущей функции остаётся `U or E`; оператор не добавляет
обёрток и не превращает обычное значение в результат. При неудаче выполнение
текущей функции сразу заканчивается, при успехе продолжается после вызова.

Суффикс пишется вплотную к выражению: `operation()?`. Условное выражение
пишется с пробелом перед вопросительным знаком: `ready ? yes : no`.
Запись `hero?.name` по-прежнему читает поле optional без выхода из функции;
чтобы сначала извлечь значение и передать ошибку, нужны скобки:
`(find_hero()?).name`.

```k run
import "std:fmt"
import "std:strings"

fun sum_all(words: &list[string]) -> int or string {
    total := 0
    for w in &words {
        n := strings.parse_int(w)?
        total += n
    }
    return ok total
}

fun main() -> void or string {
    good: list[string] = {"1", "2", "3"}
    total := sum_all(&good)?
    fmt.println("сумма {total}")
    return ok
}
```

Добавить контекст можно обычным разбором ошибки, без отдельного неявного
преобразования:

```k run
import "std:fmt"
import "std:strings"

fun age(s: &string) -> int or string {
    switch result_value in strings.parse_int(s) {
    case ok:
        n := result_value
        return ok n
    case fail:
        reason := result_value
        return fail "возраст «{s}»: {reason}"
    }
}

fun main() {
    switch result_value_1 in age("сорок") {
    case ok:
        value := result_value_1
        fmt.println(value)
    case fail:
        reason := result_value_1
        fmt.println(reason)
    }
}
```

У `T?` и у `T or E` можно передать неудачу через `?` или выбрать действие через `or`:

| пишется | при отсутствии значения или ошибке |
|---|---|
| `value := f()?` | передать `fail error` выше; для optional — вернуть `none` |
| `value := f() or return ok 0` | вернуть собственный успешный результат |
| `value := f() or 1` | взять запасное значение |
| `value := f() or break` | выйти из цикла |
| `value := f() or continue` | перейти к следующему кругу |

`or return значение` оставляет явный выбор собственного результата при
неудаче. Передача исходной ошибки пишется только через `?`; прежняя запись
без значения после `or return` не поддерживается.

Правая часть `or` вычисляется только при неудаче. Можно вкладывать `or` в
условия, аргументы и условное выражение; пропущенная ветка `&&`, `||` или `?:`
не вызывает её запасное выражение.

```k run
calls: int

fun fallback() -> int {
    calls += 1
    return 3
}

fun main() {
    a: int? = none
    b: int? = none
    assert((a or (b or 3)) == 3)
    assert(!(false && (a or fallback()) > 0))
    assert(calls == 0)
    assert((a or fallback()) == 3 && calls == 1)
}
```

`T?` — «может не быть, и это нормально» (`find`, `map.get`, `pop`), причины нет.
`T or E` — «операция не удалась», с причиной. Поэтому `User? or string` различает
найденного пользователя, `ok none` и `fail message`.

### Ошибки своего типа

Справа от `or` можно указать обычную структуру или union. У такого union нет
успешного пустого варианта: успех уже обозначается `ok`. Разбор ошибки по её
типу выполняется внутри `case fail` обычным `switch value in error`.

```k run
import "std:fmt"

struct Empty {}

struct Not_Digit {
    at: int
}

union Parse_Error {
    Empty
    Not_Digit
}

fun parse(s: &string) -> int or Parse_Error {
    if s.len == 0 {
        return fail Empty{}
    }
    n := 0
    for i in 0..s.len {
        c := s[i]
        if c < '0' || c > '9' {
            return fail Not_Digit{at: i}
        }
        n = n * 10 + int(c - '0')
    }
    return ok n
}

fun main() {
    words: list[string] = {"123", "", "12x"}
    for w in &words {
        switch result_value in parse(w) {
        case ok:
            n := result_value
            fmt.println("= {n}")
        case fail:
            reason := result_value
            switch detail in reason {
            case Empty:
                fmt.println("пусто")
            case Not_Digit:
                fmt.println("не цифра на месте {detail.at}")
            }
        }
    }
}
```

### T? — значение или ничего

`T?` — значение или `none`. Войти, только если есть, — `if x := opt { }`; запасное — `opt or 0`; наверх — `opt?`.
У выражения `opt?` тип `T`: при наличии значения оно извлекается, при `none`
текущая функция возвращает `none` либо завершается без результата, если
возвращает `void`. Вернуть `none` из функции с обычным результатом нельзя.

```k run
fun next_at(values: &list[int], index: int) -> int? {
    n := values.get(index)?
    return n + 1
}

fun main() {
    values: list[int] = {10, 20}
    assert((next_at(&values, 0) or -1) == 11)
    assert((next_at(&values, 5) or -1) == -1)
}
```

```k run
import "std:fmt"

fun find(names: &list[string], who: &string) -> int? {
    for i, n in &names {
        if n == who {
            return i
        }
    }
    return none
}

fun main() {
    names: list[string] = {"лис", "волк", "ёж"}
    if i := find(&names, "волк") {
        fmt.println("волк на месте {i}")
    }
    j := find(&names, "кот") or -1
    fmt.println("{j}")
    for {
        last := names.pop() or break
        fmt.print("{last} ")
    }
    fmt.println("")
}
```

`x?.f` — поле, когда значение есть, иначе `none`; по цепочке — `hero?.weapon?.name`
(поле, которое само `T?`, не становится `T??`). Звенья цепочки только смотрят;
в конце получается Copy-значение или строковый вид. Самостоятельная строка
создаётся через `.clone()`, с `or` задаётся запасное значение.

```k run
import "std:fmt"

struct Weapon {
    name: string
    dmg: int
}

struct Hero {
    name: string
    weapon: Weapon?
}

fun main() {
    a: Hero? = Hero{name: "Илья", weapon: Weapon{name: "булава", dmg: 7}}
    b: Hero? = Hero{name: "Алёша"}
    c: Hero?
    fmt.println(a?.weapon?.name or "без оружия")
    fmt.println(b?.weapon?.name or "без оружия")
    fmt.println("{c?.name or "никого"}, урон {a?.weapon?.dmg or 0}")
}
```

- Конец цепочки — Copy-значение или строковый вид; независимая строка получается через `.clone()`.
  Контейнер читают через `if h := &heroes.get(key) { ... h.items ... }`.

**Ожидается ошибка компиляции**

```k error
struct Bag {
    items: list[string]
}

fun main() {
    b: Bag?
    n := b?.items
}
```

### get — достать, если есть

`get` — «дай, если есть». Квадратные скобки (`hp[i]`, `prices["лук"]`, `enemies[h]`) уверены, что значение есть, и паникуют, если нет. `get` не уверен: даёт `T?` — значение или `none`, а вы решаете, что делать. У списка, словаря и пула он один и тот же:

| | уверен | может не быть | смотреть на месте | поменять на месте |
|---|---|---|---|---|
| список | `xs[i]` | `xs.get(i) or 0` | `if v := &xs.get(i)` | `if v := *xs.get(i)` |
| словарь | `m[k]` | `m.get(k) or 0` | `if v := &m.get(k)` | `if v := *m.get(k)` |
| пул | `p[h]` | `p.get(h) or ...` | `if v := &p.get(h)` | `if v := *p.get(h)` |

- `x := m.get(k) or 0` — запасное значение. `get` возвращает Copy-значение или строковый вид: у строки
  `name := m.get(k) or "нет"` — вид; у структуры — поле без копии: `m.get(k)?.hp or 0`; контейнерные значения целиком
  молча не копируют — `if v := &m.get(k)`, копия — `m[k].clone()`, вынуть — `m.remove(k)`;
- `if v := m.get(k) { ... }` — войти, только если есть (`else` — если нет); `v` — Copy-значение или строковый вид;
- `if v := &m.get(k) { ... }` — явное чтение на месте, в том числе контейнерного значения;
- `if v := *m.get(k) { ... }` — `v` — само значение в контейнере, его меняют на месте, как в `for *v in`;
- `x := m.get(k)?` — нет — уйти наверх (или `or break`, `or continue`);
- проверить, не доставая: `m.has(k)`, `pool.has(h)`, у списка — `i < xs.len`.

Пока контейнерный `v` смотрит на элемент, сам контейнер не меняют — добавление или удаление могли бы переложить элементы. Через `*v` менять можно. Заимствование начинается при присваивании вида, а новое присваивание заканчивает прежнее: компилятор учитывает ветки, выходы и повторные проходы цикла. Объявление пустого вида само по себе контейнер не блокирует. Для удаления текущего элемента при обходе pool есть исключение, описанное в разделе pool.

```k run
import "std:fmt"

fun main() {
    names: list[string]
    keep: string
    names.push("x")
    keep = (names[0]).clone()
    fmt.println(keep)
    names.push("y")
    keep = (names[1]).clone()
    fmt.println(keep)
}
```

Три способа достать из `map` — три разных смысла: `m[k]` — уверен, что есть (нет — паника),
`m.get(k)` — Copy-значение или строковый вид, если есть; `if v := &m.get(k)` явно читает без копии, `m.remove(k)` — вынимает: значение ваше, в `map`
его больше нет.

`remove(k)` возвращает `V?`, не `bool`: ноль, `false` или пустая строка под
существующим ключом — найденное значение, а не `none`. Вызов отдельной строкой
удаляет и освобождает значение. У `pool` так же: `p.remove(h)` возвращает `T?`,
делая старую ручку недействительной.

`take()` без аргументов забирает весь контейнер, оставляя пустой. А
`m[k].take()` забирает только владеющее значение и сохраняет ключ с пустым
значением типа; такое создание должно быть доступно в текущем пакете.
Ключ при этом должен существовать. Через `m[k].take(replacement)` можно явно
задать замену. Старые `m.take(k)` и `p.take(h)` заменены на
`remove` — компилятор подскажет новое имя.

```k run
import "std:fmt"

fun main() {
    m: map[string, list[int]]
    m["a"].push(7)
    mine := m.remove("a")?
    fmt.println("{mine[0]} {m.has("a")}")
    m["b"].push(8)
    value := m["b"].take()
    fmt.println("{value[0]} {m.has("b")} {m["b"].len}")
    all := m.take()
    fmt.println("{all.len} {m.len}")
}
```

Map не сортирует ключи. Новые записи добавляются в конец, но удаление ставит
последнюю запись на освободившееся место: порядок обхода после удаления может
измениться. Нужен постоянный порядок — храните его отдельно в списке.

```k run
import "std:fmt"

struct Hero {
    name: string
    hp: int
}

fun main() {
    heroes: map[string, Hero]
    heroes["илья"] = {name: "Илья", hp: 30}
    heroes["алёша"] = {name: "Алёша", hp: 20}
    fmt.println(heroes["илья"].name)                 // m[k]: есть — иначе паника
    hp := heroes.get("кощей")?.hp or 0               // m.get(k): смотрит, нет — 0
    name := (heroes.get("алёша")?.name or "никто").clone()     // поле-строка: копия конца цепочки
    gone := heroes.remove("илья") or Hero{}            // m.remove(k): вынут, теперь наш
    fmt.println("{hp} {name} {gone.hp} {heroes.len}")
}
```

Так же «или ничего» отдают `pop()` у списка, `os.env(имя)`, `ch.try_recv()`.
`h.ready()` возвращает `bool` — готова ли задача, без получения её результата.
Когда ключ или handle пришли из данных (файл, сеть, ввод), берите `get`: там их может не оказаться, и это не ошибка программы.

```k run
import "std:fmt"
import "std:os"

struct Enemy {
    name: string
    hp: int
}

fun main() {
    // map: цена по названию
    prices: map[string, int]
    prices["меч"] = 120
    prices["щит"] = 80
    sword := prices.get("меч") or 0          // есть — 120
    bow := prices.get("лук") or 0            // нет — 0, без паники
    fmt.println("меч {sword}, лук {bow}")

    if p := prices.get("щит") {               // есть — p внутри if
        fmt.println("щит стоит {p}")
    } else {
        fmt.println("щита нет")
    }

    if !prices.has("лук") {
        fmt.println("лука нет в продаже")
    }

    // pool: враги по handle; убитый — handle больше не находит
    enemies: pool[Enemy]
    orc := enemies.add(Enemy{name: "орк", hp: 30})
    bat := enemies.add(Enemy{name: "мышь", hp: 5})
    enemies.remove(bat)
    if e := *enemies.get(orc) {               // & — сам враг, меняем на месте
        e.hp -= 10
    }
    if e := *enemies.get(orc) {
        fmt.println("{e.name}: {e.hp}")
    }
    if enemies.has(bat) {
        fmt.println("мышь жива")
    } else {
        fmt.println("мыши нет")
    }

    // то же «или ничего» у других
    stack: list[int] = {1, 2}
    top := stack.pop() or -1                  // пустой — -1
    home := os.env("HOME") or "/"             // нет переменной — "/"
    fmt.println("{top} {home.len > 0}")
}
```

Список и словарь — так же, по номеру и по ключу; значения со строками и списками — смотреть и менять без копии:

```k run
import "std:fmt"

fun main() {
    hp: list[int] = {30, 10, 20}
    i := 7
    fmt.println("{hp.get(1) or 0} {hp.get(i) or -1}")   // номера 7 нет — -1
    if x := *hp.get(0) {
        x -= 5                                     // сам элемент
    }

    names: list[string] = {"лис", "волк"}
    if n := &names.get(1) {                    // явно смотрит без копии
        fmt.println("{n}: {n.len} байт")
    }

    stock: map[string, list[int]]
    stock["лук"] = {1, 2}
    if s := *stock.get("лук") {                    // список внутри словаря — на месте
        s.push(3)
    }
    if s := &stock.get("меч") {
        fmt.println("не будет: {s.len}")
    } else {
        fmt.println("мечей нет")
    }
    fmt.println("{hp[0]} {stock["лук"].len}")
}
```

### Правила: ошибки и T?

#### Ошибку нельзя не проверить; нарочно — _
**Ожидается ошибка компиляции**

```k error
fun save(path: &string) -> void or string {
    return ok
}

fun main() {
    save("игра.sav")
}
```
```k run
import "std:fmt"

fun save(path: &string) -> void or string {
    return ok
}

fun main() {
    switch e in save("игра.sav") {
    case fail:

        fmt.println("не сохранилось: {e}")
        _ = save("копия.sav")
        fmt.println("готово")

    case ok:
        _ = save("копия.sav")
        fmt.println("готово")
    }
}
```

#### T? — не само значение: сначала достают (or, if :=)
**Ожидается ошибка компиляции**

```k error
fun main() {
    prices: map[string, int]
    p := prices.get("лук")
    total := p + 1
}
```
```k run
import "std:fmt"

fun main() {
    prices: map[string, int]
    prices["лук"] = 40
    p := prices.get("лук") or 0
    if q := prices.get("лук") {
        fmt.println("есть: {q}")
    }
    fmt.println("{p + 1}")
}
```

#### ? передаёт ошибку в результат T or E (main может возвращать void or string)
**Ожидается ошибка компиляции**

```k error
import "std:strings"

fun main() {
    n := strings.parse_int("12")?
}
```
```k run
import "std:fmt"
import "std:strings"

fun double(s: &string) -> int or string {
    n := strings.parse_int(s)?
    return ok n * 2
}

fun main() {
    switch result_value in double("21") {
    case fail:
        e := result_value

    case ok:
        v := result_value

        fmt.println("{v}")
    }
}
```
