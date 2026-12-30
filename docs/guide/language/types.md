## Структуры, перечисления, union

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#types)

### struct

```k run
import "std:fmt"

struct Vec {
    x, y: f64
}

struct Unit {
    name: string
    hp: int
    pos: Vec
    tags: list[string]
}

fun main() {
    u: Unit = {name: "Аня", pos: {x: 1, y: 2}}
    u.tags.push("герой")
    u2 := Unit{name: "Орк", hp: 30}           // тип перед { — где его не видно
    fmt.println("{u.name} {u.hp} {u.pos.x} {u.tags.len} | {u2.name} {u2.hp}")
    debug(u)
}
```

- Поля по именам `{name: "Аня"}` или по порядку `{1, 2}` — не вперемешку.
- Структура со строкой перемещается; независимая копия задаётся `.clone()`. Структура с `list/map/pool/box` перемещается, независимая копия — `.clone()`, если поля поддерживают стандартное клонирование. Ресурс со своим `@drop` не является Copy и не поддерживает встроенную `.clone()`; его дублируют отдельным явным вызовом обычной функции ([ниже](https://aamorous.github.io/Kontur/ru.html#drop)).
- Структура из сравнимых полей, включая строки, списки, массивы, optional и union, сравнивается `==` и `!=` по значениям полей. Хешируемость проверяется отдельно: структура со строкой подходит для ключа `map`, со списком или ресурсом — нет.

### enum и set

В `enum` и `union` пишите каждый вариант с новой строки без запятой. Команда `kontur fmt` так же оформит старую запись с запятыми. Внутри типа, например `map[string, int]`, запятая остаётся.

```k run
import "std:fmt"

enum Button {
    Left
    Right
    Jump
    Run
}

fun main() {
    b := Button.Jump
    fmt.println("{b} {int(b)}")              // печатается по имени
    held: set[Button]
    held += Button.Jump                     // добавить; -= — убрать
    held += Button.Run
    combo: set[Button] = {Button.Run, Button.Jump}
    if combo - held == {} {                 // combo без нажатых пусто: нажаты все
        fmt.println("комбо!")
    }
    if held.has(Button.Left) {
        fmt.println("влево")
    }
    for x in &held {
        fmt.print("{x} ")
    }
    fmt.println("({held.len})")
}
```

`set[E]` — по биту на значение в одном числе (до 64 значений): `|` объединение, `&` общее, `-` без, `s.has(x)` — есть ли (как у `map` и `pool`; `in` — только в `for`).

Из числа — `Button(n)`: значения идут от 0, а число вне их — паника на месте (константа — ошибка компиляции). Значения, которого нет в `switch` и в `set`, не бывает.

Для файлов и сетевых протоколов можно задать значения явно и выбрать тип хранения, например `u32`. Следующее без числа — на один больше предыдущего. `for x in &Format` идёт по значениям, `Format(n)` проверяет, что такое число есть. `set` у таких перечислений нет: биты не по порядку.

```k run
import "std:fmt"

enum Format u32 {
    RGBA8 = 37
    BGRA8 = 44
    D32 = 126
}

fun main() {
    f := Format.BGRA8
    fmt.println("{f} {int(f)} {size_of(Format)}")
    for x in &Format {
        fmt.print("{x}={int(x)} ")
    }
    fmt.println("{Format(126)}")
}
```

### union

У простого union есть `==` и `!=`: сравниваются тег и активное значение,
не padding. `u.get(T)` возвращает `T?` без паники. `u.take(T, replacement)`
забирает совпавший вариант и записывает явную замену union; при несовпадении
сохраняет union и возвращает `none`. Пустого состояния у обычного union нет.
`if v := &u.get(T)` явно создаёт вид, `if v := *u.get(T)`
даёт изменить исходное значение. У enum `Mode.parse(number)` и
`Mode.parse("Name")` возвращают `Mode?`; старое `Mode(x)` сохраняет панику.

```k run
import "std:fmt"

enum Mode {
    Idle
    Run
}

union Payload {
    int
    bool
}

fun main() {
    p: Payload = 42
    n := p.get(int) or 0
    mode := Mode.parse("Run") or Mode.Idle
    missing := Mode.parse(99)
    fmt.println("{n} {mode} {missing == none}")
}
```

Одно из нескольких — и какое именно. `switch v in x` — по типу; `v` внутри ветки — то самое значение, уже нужного типа.

```k run
import "std:fmt"

struct Pressed {
    button: string
}

struct Moved {
    x, y: int
}

struct Quit {}

union Event {
    Pressed
    Moved
    Quit
}

fun show(e: &Event) {
    switch v in e {
    case Pressed:
        fmt.println("нажата {v.button}")
    case Moved:
        fmt.println("мышь: {v.x}, {v.y}")
    case Quit:
        fmt.println("выход")
    }
}

fun main() {
    events: list[Event]
    events.push(Pressed{button: "Пуск"})     // значение варианта — сразу Event
    events.push(Moved{x: 3, y: 4})
    events.push(Quit{})
    for e in &events {
        show(e)
    }
    missing: Event? = none
    if e := missing {
        show(&e)
    } else {
        fmt.println("ничего")
    }
    m: Event = Moved{x: 1, y: 1}
    switch v in *m {                         // изменяет значение внутри
    case Moved:
        v.x = 100
    default:
    }
    show(&m)
}
```

Пока `case` смотрит на значение, само значение не меняют (вариант мог бы смениться) — это ошибка компиляции.

### Проверка типа: is

`value is Type` возвращает `bool`. У union он проверяет активный вариант:

```k run
import "std:fmt"

union Value {
    int
    string
}

fun main() {
    value: Value = "привет"
    fmt.println("{value is string} {value is int}")
    if value is string {
        fmt.println("это строка")
    }
    switch item in value {
    case int:
        fmt.println("число: {item}")
    case string:
        fmt.println("строка: {item}")
    }
}
```

У обычного значения проверяется точное совпадение типа, без числового
расширения. Режим заимствования не меняет тип значения: и своя строка, и её
читающий вид удовлетворяют `is string`. `distinct` сохраняет свою идентичность.

```k run
fun main() {
    n: i8 = 7
    assert(n is i8 && !(n is int))
    values: list[int] = {1, 2}
    assert(values is list[int] && !(values is list[string]))
    maybe: int? = none
    assert(maybe is(int?))
}
```

`is` не перемещает и не клонирует значение, не извлекает вариант и не меняет
тип переменной внутри `if`. Для извлечения остаются `switch item in value` и
`value.get(Type)`. Сам тип union тоже совпадает: `value is Value` — `true`.
Вложенные union, optional, box и result автоматически не разворачиваются.
Например, `maybe is int` — `false` даже при наличии числа; наличие проверяется
через `if n := maybe`. Проверка типа результата не снимает обязанность
обработать `ok`/`fail`.

Приоритет `is` такой же, как у сравнений: `value is int && ready`.
Optional, result и тип функции справа группируют: `value is (int?)`,
`value is (int or string)`, `callback is (fun() -> int)`.
`value is int ? a : b` — обычный выбор по условию.
Левая часть вычисляется ровно один раз, даже когда ответ известен из типа;
короткое замыкание `&&`/`||` сохраняется.

`is` — контекстный оператор: существующие имена функций и полей `is`
остаются допустимыми, например `scene.is(context, "menu")`.

### distinct и раскладка в памяти

Новый тип объявляют как `distinct Имя: БазовыйТип`: двоеточие после имени
обязательно, в том числе в `pub distinct` и `file distinct`.

Нативный C backend с поддержкой @align(16); браузерный xcc не гарантирует это выравнивание.

```k run native requires=Нативный C backend с поддержкой @align(16); браузерный xcc не гарантирует это выравнивание.
import "std:fmt"
import "std:math"

distinct Meters: f64
distinct Seconds: f64

@packed
struct Header {
    tag: u8
    size: u32
}

@align(16)
struct Uniforms {
    light: vec3
    power: f32
}

struct Vertex {
    pos: vec3
    uv: vec2
}

fun main() {
    d: Meters = 100
    t := Seconds(9.58)
    fmt.println("{f64(d) / f64(t):.2} м/с")
    fmt.println("{size_of(Header)} {align_of(Uniforms)} {size_of(Vertex)} {offset_of(Vertex, uv)}")
    fmt.println("{math.bits(f32(1)):x}")
}
```

- `distinct` — то же значение, но свой тип: метры с секундами не сложатся без явного приведения. Так же у вектора (`distinct Color: vec4`: считается как вектор, `vec4(c)` и `Color(v)` — явно) и у ручки (`distinct MeshId: handle[Mesh]`, `distinct TexId: handle[Tex]` не перепутать, а в свой `pool` такая ручка подходит).
  Числовой `distinct` сохраняет свой тип в арифметике, сравнениях, обобщениях и
  при выборе перегрузки. Смешивание с базовым типом требует явного приведения;
  подходящий литерал может сразу получить ожидаемый тип `distinct`.
- `@packed` — поля без промежутков (файлы, сеть); невыровненные поля можно читать/писать прямо, но нельзя передавать через `*`; `@align(N)` — адрес кратен N (uniform-буфер GPU).
- Аннотация относится к следующему объявлению: `@packed` и `@align(N)` — к структуре,
  `@drop`, `@safe`, `@inline`, `@discardable`, `@test` — к процедуре.
  Повторы, лишние аргументы и неподходящее объявление — ошибки. Размер `@align(N)` —
  степень двойки до 4096; слишком большое число не обрезается.
- `@align(64)` у поля — поле с границы в 64 байта, на своей кэш-строке: счётчики разных потоков не мешают друг другу (`struct Stats { @align(64) hits: atomic[int] ... }`).
- `size_of`, `align_of`, `offset_of` — постоянные при сборке, как в C: раскладка вершины для Vulkan.

**Ожидается ошибка компиляции**

```k error
distinct Meters: f64
distinct Seconds: f64

fun main() {
    d: Meters = 100
    t: Seconds = 9.58
    x := d + t
}
```

Пиксели и миллиметры — то же самое для интерфейса. Размер кнопки задаётся в миллиметрах (под палец, на любом экране одинаковый), рисуется — в пикселях; перевод — одна процедура с плотностью экрана, и перепутать единицы в остальном коде нельзя:

```k run
import "std:fmt"

distinct Px: f32
distinct Mm: f32
distinct Dpi: f32

fun to_px(m: &Mm, dpi: &Dpi) -> Px {
    return Px(f32(m) / 25.4 * f32(dpi))
}

fun to_mm(p: &Px, dpi: &Dpi) -> Mm {
    return Mm(f32(p) * 25.4 / f32(dpi))
}

struct Button {
    x, y: Px
    w, h: Px
}

fun main() {
    phone: Dpi = 440
    finger: Mm = 9
    side := to_px(finger, phone)
    b := Button{x: 16, y: 16, w: side, h: side}
    b.x += side / 2
    gap := Px(8)
    total := b.w * 3 + gap * 2
    fmt.println("палец {f32(finger)} мм = {f32(side):.0} px на {f32(phone)} dpi")
    fmt.println("три кнопки с зазорами: {f32(total):.0} px = {f32(to_mm(total, phone)):.1} мм")
    fmt.println("{b.x > side} {f32(b.x):.1}")
}
```

- Внутри одного типа — как с числами: `Px + Px`, `Px * 3`, `Px / 2`, сравнение; литерал (`gap: Px = 8`, `{x: 16}`) подходит сам.
- Разные — только через перевод: `Px + Mm` — ошибка, как и `Meters + Seconds`; `f32(p)` — снять тип, `Px(x)` — надеть.
- Так же удобно: `distinct Tile: int` (клетки карты) против пикселей, `distinct Gold: int` против опыта, `distinct Radians: f32` против градусов, `distinct EntityId: u32` — номер не спутать с количеством.

**Ожидается ошибка компиляции**

```k error
distinct Px: f32
distinct Mm: f32

fun main() {
    margin: Mm = 4
    x: Px = 100
    x += margin
}
```

### Правила: структуры, перечисления, union

#### У структуры только объявленные поля
**Ожидается ошибка компиляции**

```k error
struct Hero {
    name: string
    hp: int
}

fun main() {
    h: Hero = {name: "Аня", mana: 5}
}
```
```k run
import "std:fmt"

struct Hero {
    name: string
    hp: int
    mana: int
}

fun main() {
    h: Hero = {name: "Аня", mana: 5}
    fmt.println("{h.name} {h.hp} {h.mana}")
}
```

#### Значение перечисления пишут с его типом: Dir.Up (в case — просто Up)
**Ожидается ошибка компиляции**

```k error
enum Dir {
    Up
    Down
}

fun main() {
    d := Up
}
```
```k run
import "std:fmt"

enum Dir {
    Up
    Down
}

fun main() {
    d := Dir.Up
    switch d {
    case Up:
        fmt.println("вверх")
    case Down:
        fmt.println("вниз")
    }
}
```

#### switch по union разбирает все его типы (или default)
**Ожидается ошибка компиляции**

```k error
struct Rect {
    w, h: f64
}

struct Circle {
    r: f64
}

union Shape {
    Rect
    Circle
}

fun main() {
    s: Shape = Rect{w: 2, h: 3}
    switch v in s {
    case Rect:
    }
}
```
```k run
import "std:fmt"

struct Rect {
    w, h: f64
}

struct Circle {
    r: f64
}

union Shape {
    Rect
    Circle
}

fun area(s: &Shape) -> f64 {
    switch v in s {
    case Rect:
        return v.w * v.h
    case Circle:
        return 3.14 * v.r * v.r
    }
    return 0
}

fun main() {
    fmt.println("{area(Rect{w: 2, h: 3})} {area(Circle{r: 1})}")
}
```
