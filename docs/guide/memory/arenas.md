## Арены

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#arenas)

Арена — память уровня, документа, кадра: строки и место под элементы списков выделяются в её блоках. `reset()` начинает новую порцию памяти; блоки сохраняются и после прогрева используются без новых `malloc`. Полностью арена освобождается при выходе из области жизни.

```k run
import "std:fmt"

struct Enemy {
    name: string
    hp: int
}

struct Level {
    mem: arena
    tiles: list[int] in mem              // элементы — в арене mem
    enemies: list[Enemy] in mem
    title: string                           // а это — в обычной куче
}

fun spawn(es: *list[Enemy]) {
    es.push({name: "орк", hp: 10})       // растёт в арене и здесь
}

fun load(n: int) -> Level {
    l: Level = {title: "лес"}
    for i in 0..n {
        l.tiles.push(i)
    }
    spawn(*l.enemies)
    return l                             // уходит целиком, вместе с ареной
}

fun main() {
    l := load(1000)
    fmt.println("{l.title}: {l.tiles.len} клеток, {l.enemies[0].name}, занято {l.mem.used()} байт")

    frame: arena                         // память кадра
    for k in 0..3 {
        visible: list[int] in frame
        for i in 0..100 {
            visible.push(i * k)
        }
        fmt.println("кадр {k}: {visible.len}, {frame.used()} байт")
        frame.reset()                     // всё сразу; visible — пустой
    }
}                                        // l и frame освобождаются здесь
```

- **`a: arena = {}`** — локальная переменная; поле объявляется `a: arena`. Арена освобождается сама в конце своей области или вместе со структурой. Блоки — по 64 КБ и больше.
- **`nums: list[T] in a`** — локальная переменная (арена — переменная этой же процедуры). Список начинается пустым; можно явно дописать `= {}`. Поле пишут так же: `nums: list[T] in a`, арена — поле той же структуры выше списка. Список растёт в арене везде, в том числе через `*nums` в другой процедуре.
- **`a.reset()`** — всё сразу: списки в ней становятся пустыми, ими можно пользоваться дальше. Выделенные блоки сохраняются для повторного использования — после прогрева `malloc` не зовётся вовсе. **`a.used()`** — сколько байт занято.
- **В арене лежит место под элементы.** То, чем владеют сами элементы (`string`, вложенные `list`), — в куче и освобождается как обычно.
- `nums.clone()` и `nums.take()` у списка из арены — копия в куче: она может пережить арену.

Что не переживёт арену, компилятор не выпустит:

**Ожидается ошибка компиляции**

```k error
fun items() -> list[int] {
    level: arena
    nums: list[int] in level
    nums.push(1)
    return nums
}

fun main() {
    _ = items()
}
```

**Ожидается ошибка компиляции**

```k error
import "std:fmt"

fun main() {
    level: arena
    nums: list[int] in level
    nums.push(1)
    for x in &nums {
        level.reset()
    }
}
```

| что | почему нельзя |
|---|---|
| `ys := nums`, `return nums`, `f(nums)` по значению | список освободится вместе с ареной; копия в куче — `nums.clone()` |
| `nums = {...}`, `Level{tiles: ...}` | список в арене начинается пустым и остаётся в ней: `clear` и `push` |
| `a = b` | то, что было в `a`, осталось бы без памяти |
| `other := level`, пока в ней списки | списки здесь живут, пока жива она |
| `a.reset()` у `*arena`-параметра | сбрасывает арену её хозяин: в ней могут быть списки того, кто её дал |
| поле-арена ниже своего списка | арена освобождается после того, что в ней |

### Строки в явной арене

`title: string in frame = source` показывает, где лежат байты строки. Подстановка собирается в `frame`, обычная строка копируется туда. Неявный `temp` не используется. Арена локальной строки — локальная переменная или `*arena`-параметр. У поля строки арена — поле той же структуры, объявленное выше.

Начало каждого кадра видно по `frame.reset()`. `draw_text` в этом примере читает строку сразу. Если очередь рисования хранит сами строки до отправки кадра, сбрасывать их арену нужно после обработки очереди.

```k run
import "std:fmt"

fun draw_text(text: &string) {
    fmt.println(text)
}

fun main() {
    frame: arena
    for tick in 0..3 {
        frame.reset()
        fps := 120 + tick
        title: string in frame = "FPS: {fps}"
        draw_text(title)
    }
}
```

Помощник получает арену по ссылке. Выделение не портит прежние строки. Процедура с результатом `-> &string` может вернуть вид, связанный с переданной ареной; компилятор знает, что результат не переживёт её сброс. Сбрасывает переданную арену её владелец, не помощник.

```k run
import "std:fmt"

fun caption(memory: *arena, fps: int) -> &string {
    text: string in memory = "FPS: {fps}"
    return text
}

fun hud_caption(memory: *arena, fps: int) -> &string {
    return caption(*memory, fps)       // вид остаётся связан с той же ареной
}

fun main() {
    frame: arena
    first := hud_caption(*frame, 120)
    second := hud_caption(*frame, 121)
    fmt.println("{first}; {second}")
}
```

Две арены независимы. Список и строки могут пользоваться одними блоками:

```k run
import "std:fmt"

fun main() {
    frame: arena
    scratch: arena
    heading: string in frame = "Объекты"
    visible: list[int] in frame
    for n in 0..3 {
        scratch.reset()
        line: string in scratch = "Объект {n}"
        visible.push(n)
        fmt.println(line)
    }
    fmt.println("{heading}: {visible.len}")
    frame.reset()
    fmt.println("список после reset: {visible.len}")
}
```

Переприсваивание остаётся в той же арене и выделяет новые байты. До reset старые байты сохраняются. После reset разрешено присвоить новое значение; читать прежнее нельзя.

```k run
import "std:fmt"

fun main() {
    frame: arena
    title: string in frame
    for n in 0..3 {
        frame.reset()
        title = "Кадр {n}"
        fmt.println(title)
    }
}
```

Самостоятельная строка из арены получается через явную `.clone()`, включая возврат, поле и элемент контейнера. Для заимствованного чтения пишут `&`.

```k run
import "std:fmt"
import "std:temp"

fun main() {
    frame: arena
    title: string in frame = "Сохранённое сообщение"
    saved: list[string]
    saved.push(title.clone())
    temp.reset()                    // другая память: title ещё существует
    fmt.println(title)
    frame.reset()
    fmt.println(saved[0])
}
```

Сброс учитывается и для срезов, и для результатов помощников, и через вызовы/колбэки. Использование после сброса — ошибка сборки:

**Ожидается ошибка компиляции**

```k error
fun main() {
    frame: arena
    title: string in frame = "FPS: 120"
    frame.reset()
    assert(title.len > 0)
}
```

**Ожидается ошибка компиляции**

```k error
fun caption(memory: *arena) -> &string {
    text: string in memory = "FPS: 120"
    return text
}

fun main() {
    frame: arena
    title := caption(*frame)
    frame.reset()
    assert(title.len > 0)
}
```

Таблица `counts: map[string, int] in frame` размещает записи и индекс в арене. Вызов `frame.reset()` опустошает таблицу. Для большого диапазона адресов есть `frame.reserve_virtual(bytes)`, результат `bool` сообщает об успехе. После сброса `frame.trim()` возвращает ОС свободные страницы, сохраняя адресный резерв.

`arena.free()` заменён на `arena.reset()`; старого псевдонима нет. Reset опустошает списки, делает виды строк недействительными и сохраняет выделенные блоки. Обычный `list[string] in frame` размещает в арене массив элементов; байты владеющих строк в нём по-прежнему отдельные.

### Строковые поля и память кадра

Структура владеет ареной вместе с её строками. Её можно вернуть из процедуры,
переместить в список или map. Clone создаёт независимые арену и поля. Вынесенный
вид `title := &labels.title` остаётся связанным с хозяином. Обычное
`saved := labels.title` сохраняет вид; `saved := labels.title.clone()`
сохраняет самостоятельную строку. Обычное поле `string` продолжает хранить самостоятельную строку.

```k run
import "std:fmt"

struct Labels {
    memory: arena
    title: string in memory
    subtitle: string in memory
    values: list[int] in memory
}

fun fill(labels: *Labels, fps: int) {
    labels.title = "FPS: {fps}"
    labels.subtitle = "Подготовлено"
    labels.values.push(fps)
}

fun main() {
    labels: Labels = {title: "Готово"}
    labels.memory.reserve(65536)
    for fps in 120..123 {
        labels.memory.reset()
        fill(*labels, fps)
        fmt.println("{labels.title}: {labels.values[0]}")
    }
    copy := labels.clone()
    saved := labels.title.clone()
    labels.memory.reset()
    assert(labels.title == "" && labels.subtitle == "" && labels.values.len == 0)
    assert(copy.title == "FPS: 122" && saved == "FPS: 122")
}
```

Сброс арены поля опустошает и строковые поля, и связанные списки. Присваивание
`labels.title = "..."` выделяет новые байты в её арене, старые живут до reset.
Меняющему помощнику дают `*Labels`: отдельный `*labels.title` не передаёт привязку
к арене и потому запрещён. Строка `in` читается как вид; для изменения текста её
переприсваивают. Общие строки в каждой команде `list[string]` этим не становятся:
массив элементов и самостоятельные байты его строк — разные размещения.

**Ожидается ошибка компиляции**

```k error
struct Labels {
    memory: arena
    title: string in memory
}

fun main() {
    labels: Labels = {title: "До сброса"}
    borrowed := &labels.title
    labels.memory.reset()
    assert(borrowed.len > 0)
}
```

### Подготовка памяти и метрики

| Метод | Значение |
|---|---|
| `a.reserve(bytes)` | суммарный резерв не меньше bytes; существующие данные сохраняются |
| `a.used()` | запрошенные байты, без выравнивания и служебных заголовков |
| `a.reserved()` | сумма ёмкостей блоков, без служебных заголовков |
| `a.peak()` | максимум used за всё время жизни арены |
| `a.growths()` | сколько блоков было выделено |
| `a.reset()` | used становится 0; резерв, пик и счётчик сохраняются |

```k run
fun main() {
    frame: arena
    frame.reserve(65536)
    fps := 120
    text: string in frame = "FPS: {fps}"
    assert(text == "FPS: 120")
    assert(frame.used() > 0 && frame.reserved() >= 65536)
    peak := frame.peak()
    blocks := frame.growths()
    frame.reset()
    assert(frame.used() == 0 && frame.peak() == peak && frame.growths() == blocks)
}
```

Reserve задаёт суммарную ёмкость, а не обещает любой размер непрерывного выделения:
для нуля новых выделений прогревают настоящую нагрузку и проверяют growths.
В kengine CPU-очередь Canvas использует свою арену; начало кадра сбрасывает её
и восстанавливает подготовленные вместимости. Текст профайлера использует другую
арену и не занимает неявный temp.

В gfx на каждый из 2–3 кадров в полёте выделена отдельная фиксированная арена
команд и CPU staging для вершин, индексов, uniform и instancing. Её переиспользуют
после сигнала fence; занятый слот возвращает busy без ожидания и без сброса памяти.
Резерв задают при создании device; превышение лимита возвращает ошибку.
CPU-очередь можно очистить после копирования в staging: GPU читает собственный
буфер своего слота. У будущего backend с прямым чтением CPU-памяти этот срок
должен определяться завершением GPU, а не возвратом submit.

Профайлер показывает used/reserved/peak CPU-арен и новые блоки за кадр,
память всех flight-арен, занятые слоты и номер завершённой отправки. Flight-метрики
считают CPU staging/команды/сортировку; они не являются замером всей видеопамяти
или внутренних выделений драйвера. FPS и CPU/GPU timing остаются отдельными метриками.
