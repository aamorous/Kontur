## C и unsafe

[Открыть в интерактивной книге](https://aamorous.github.io/kontur-lang/#c)

### Заголовок как пакет

Заголовок C с именем — это пакет. Kontur читает его сам (препроцессором того же компилятора C) и берёт функции, структуры, перечисления и `#define` с числами. Приставка снимается: `SDL_CreateWindow` — `sdl.CreateWindow`. Библиотека подключится сама.

```k native requires=Нативный проект с установленной SDL3; браузерный импорт C-заголовков недоступен.
import sdl "SDL3/SDL.h"

@safe sdl.Init, sdl.Quit, sdl.Delay      // эти безопасны: зовутся где угодно

fun main() {
    sdl.Init(sdl.INIT_VIDEO)
    defer sdl.Quit()
    unsafe {
        w := sdl.CreateWindow("Игра", 800, 600, 0)   // строка C — из самой строки
        r := sdl.CreateRenderer(w, {})                // {} — NULL
        e: sdl.Event
        for sdl.PollEvent(addr(e)) {
            if e.type == sdl.EVENT_QUIT {
                return
            }
        }
    }
}
```

- Безопасные функции отмечают в коде: `@safe sdl.GetTicks, sdl.Delay`. Остальные вызываются только в `unsafe { }`: компилятор не знает, что они делают с памятью.
- Параметр `const char *` принимает строку Kontur — ноль в конец добавляется сам.
- Массив в структуре C — массив Kontur (`char deviceName[256]` — `u8[256]`, строка из него — `string(p.deviceName)`), указатель на функцию — `fun(...)`: его зовут и кладут в него свою процедуру. `typedef` такого указателя — тип: `vk.PFN_vkCreateDevice(p)` в `unsafe` — функция по адресу.
- Приставка снимается и без `_`: `vkCreateInstance` — `vk.CreateInstance`, `VkInstance_T` — `vk.Instance_T`.
- Что получилось, показывает `kontur bind "SDL3/SDL.h" sdl`. Свой заголовок рядом — `import gm "game.h"`, его `game.c` соберётся сам. На Apple вместо него выбирается соседний `game.m`, если он есть; явный `import "game.m"` тоже поддержан. Нужен Clang или GCC с Objective-C, `libobjc` добавляется автоматически.
- Без имени пакет называется по файлу: `import "string.h"` — `string.memcpy`, `import "vulkan/vulkan.h"` — `vulkan`. Если имя занято или не годится (`import "3d.h"`), компилятор попросит дать своё.

Целый аргумент функции C принимает любой целый тип Kontur. Во всех сборках проверяется,
помещается ли значение в фактический тип C. Намеренное усечение пишут явно через `as`.
Целый результат расширяется до `i64` либо `u64`. Поэтому `size_t`, `long`,
`GLsizeiptr` не требуют разных вызовов для Linux, Windows и web. Их поля,
массивы, указатели и выходные параметры сохраняют исходные платформенные размеры.
Сохранение результата в `i32`/`u32` требует явного сужения.
Результат C-функции можно игнорировать без `_ =`.

Импорт видит и глобальные C-переменные: `stdio.stdout`, `errors.errno` и
`extern int x`; изменение — в `unsafe`. Имена своих переменных и полей
изолированы от макросов C. C-тип с именем встроенного типа получает `_`:
`lib_box` становится `lib.box_`, аналогично `list_`, `map_`, `str_`, `vec2_`.

### Обёртки: @resource, @errors, @wrap

Безопасная прослойка над библиотекой C — в три вида строк. `@resource` — указатель C, который отпускается сам и один раз; `@errors` — откуда текст ошибки; `@wrap` — обычная процедура Kontur над функцией C, с проверкой `NULL`/`false` и переводом типов. Для целого статуса условие ошибки задают явно: `void or string fail negative`, `void or string fail nonzero` или `void or string fail zero`.

```k native requires=Нативный проект с установленной SDL3; браузерный импорт C-заголовков недоступен.
import sdl "SDL3/SDL.h"

@resource Window = sdl.Window, drop sdl.DestroyWindow
@errors sdl = sdl.GetError
@wrap create_window = sdl.CreateWindow(title, w, h, flags) Window or string
@wrap window_size = sdl.GetWindowSize(win, out w, out h) int, int
@wrap update = sdl.UpdateTexture(tex, {}, pixels: list[u8]) void or string fail negative

fun start() -> void or string {
    win := create_window("Контур", 800, 600, 0)?
    w, h := window_size(win)
    return ok
}                               // SDL_DestroyWindow(win) — сам, один раз
```

- Аргументы `@wrap` — по порядку параметров C: имя — параметр обёртки (`const char *` — `string`, указатель на ресурс — ресурс, `int` — `int`), `out x` — результат через указатель, `data: string` / `data: list[u8]` — указатель и длина, остальное (`0`, `{}`) — как написано.
- `T or string` или `void or string` превращает `false` и `NULL` в `fail message`; целый результат требует `fail negative|nonzero|zero`; текст — из функции `@errors`. Несколько успешных значений записываются `(A, B) or string`.
- Ресурс перемещается; встроенная `.clone()` запрещена. Дублирование средствами C-библиотеки задают обычной явно вызванной функцией, например `duplicate(window)`, с обычной обработкой возможной ошибки. `Window{ptr: p}` и запись в `.ptr` — только в `unsafe`.
- Сырой указатель в `@wrap` — ошибка компиляции: ему нужен `@resource`, `out` или буфер. Автор обёртки подтверждает, что C не сохраняет переданные строки/буферы после вызова, а возвращаемый ресурс принадлежит обёртке. API с сохранением указателя или зависимым ресурсом требует собственной обёртки с подходящим владельцем и `unsafe` внутри.

### Своё объявление и unsafe

```k run native requires=Нативный импорт заголовков math.h и string.h.
import "std:fmt"
import "std:temp"
import "math.h"
import "string.h"

@safe extern fun sqrt(x: f64) -> f64           // безопасная: зовётся где угодно

extern fun strlen(s: ptr[u8]) -> u64           // остальные — только в unsafe

fun main() {
    fmt.println("{sqrt(2):.4}")
    nums: i32[4]
    unsafe {
        n := strlen(temp.cstr("Пуск"))       // temp.cstr: строка с нулём в конце
        p: ptr[i32] = addr(nums[0])            // addr(x): указатель на место
        p[1] = 9                             // память по указателю — без проверок
        fmt.println("{n} {nums[1]}")
    }
}
```

- `ptr[T]` — указатель C, `ptr[void]` — `void *`. Хранить и передавать его можно где угодно; разыменовывать, `addr(x)`, `new(T)`, `free(p)`, C-функции без `@safe` — только в `unsafe`.
- Память GPU и файлов: `p + n` — на `n` элементов дальше, `u64(p)` и `ptr[T](n)` — адрес как число (выровнять), `ptr[T]` идёт туда, где `ptr[void]`, сам. `p[0..n]` — список-вид на память по указателю: по нему ходят `for`, его читают по номеру.
- `ptr[ptr[T]]` указывает на другой указатель. `ptr[T[N]]` указывает на массив, `ptr[T][N]` хранит массив указателей. `ptr[T]?` — optional с указателем, `ptr[T?]` — указатель на optional.
- `dst.copy_from(src)` — элементы одним `memmove`, сколько влезет (результат — сколько); у списков из чисел, векторов и таких структур. У своих списков — без `unsafe`: `n := xs.copy_from(ys)`, часть — через параметр `dst: *list[T]` и `*xs[2..4]`.
- `export fun` — процедура, которую зовёт C (или движок после `dlopen`) по её имени.
- У `extern` и `export` параметры — числа, `bool`, перечисления и `ptr[T]`. Строку в C даёт `temp.cstr(s)`.

```k error
import "std:temp"
import "string.h"

extern fun strlen(s: ptr[u8]) -> u64

fun main() {
    n := strlen(temp.cstr("x"))
}
```

### Ассемблер внутри функции

Внутри `unsafe` можно написать `asm(a, b, out sum)`. Имена без модификатора передают значения в регистры. `out sum` записывает результат в существующую изменяемую переменную. Каждая строка в кавычках добавляет инструкцию в тот же блок. Компилятор выбирает регистры и подставляет их имена вместо `{a}`, `{b}` и `{sum}`.

```k run native id=inline-asm-sum requires=Нативная сборка для ARM64 или AMD64 с Clang или GCC.
import "std:fmt"

fun main() {
    a: u64 = 9
    b: u64 = 4
    sum, diff: u64
    unsafe {
        when build.arch == "arm64" {
            asm(a, b, out sum, out diff) {
                "add {sum}, {a}, {b}"
                "sub {diff}, {a}, {b}"
            }
        } else when build.arch == "amd64" {
            asm(a, b, out sum, out diff) {
                "mov {a}, {sum}"
                "add {b}, {sum}"
                "mov {a}, {diff}"
                "sub {b}, {diff}"
            }
        } else {
            sum = a + b
            diff = a - b
        }
    }
    fmt.println("{sum} {diff}")
}
```

Для короткой инструкции без операндов на ARM64 достаточно `asm() { "yield" }` внутри `unsafe`. Для переносимого пакета используйте `when build.arch` или файлы `_arm64.k` и `_amd64.k`. Для WebAssembly предусмотрите реализацию на Kontur.

- Операндом может быть имя целого числа, сырого указателя, `f32` или `f64`. Вход передаётся по значению. Каждый `out` получает отдельный от входов регистр. Запишите в него результат до первого чтения и на каждом пути выхода из блока.
- Внутри строки пишутся имена операндов в фигурных скобках. Для буквальных скобок используются `{{` и `}}`, знак `%` пишется один раз. Текст проверяет нативный ассемблер. Для AMD64 используется синтаксис AT&T.
- Блок может читать и менять память и флаги процессора. Программист отвечает за адреса и должен сохранять стек и все регистры, кроме объявленных выходов. Управление возвращается в Kontur через конец блока.
