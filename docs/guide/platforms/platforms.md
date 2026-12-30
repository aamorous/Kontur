## Разные платформы и when

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#platforms)

`when` также знает `build.debug` и флаги сборки. Импорт для условия `when` не нужен;
в обычном выражении нужен `import "std:build"`. Флаг без значения — `true`,
`=false` выключает его, остальные значения — строки. Неизвестный флаг — ошибка.

```sh
kontur build game.k --debug -Drenderer=webgpu -DTRACE
kontur check game.k --os web -Drenderer=webgpu
```

```k
when build.debug {
    fun trace() {
        /* отладка */
    }
}
when build.renderer == "webgpu" {
    /* только выбранный backend */
}
when build.TRACE {
    /* включённый флаг */
}
```

Определения сборки передаются через `-Drenderer=webgpu -DTRACE`.
Макросы C задаются отдельно: `@c("flag", "-DTRACE")` или `--c-flag "-DTRACE"`.
`build.debug` включён у `run`, тестов, `--debug`, `--dev` и санитайзеров;
`--plain` проверяет выпуск.

Платформа — та, где собирают, или `--os linux|windows|macos|android|ios|web` и `--arch amd64|arm64|wasm32` (`x64` и `x86_64` — то же, что `amd64`, `aarch64` — что `arm64`): `kontur build game.k --os windows` даёт `game.exe`. Компилятор C под чужую платформу находится сам: MinGW или zig для Windows, NDK для Android (`ANDROID_NDK_HOME` или `ANDROID_HOME`), `emcc` из emsdk для web, Xcode для macOS и iOS (на Mac), zig для macOS с Linux и Windows; свой — `--cc` или `KONTUR_CC`. Под Android и iOS по умолчанию `arm64`, под web — `wasm32` (`--os web` даёт `x.js` и `x.wasm`, `-o index.html` — страницу).

Код под платформу пишут двумя способами — и оба без препроцессора:

- **Файлы**: в пакете `log_android.k` соберётся только под Android, `log_linux.k` — под Linux (ещё `_windows`, `_macos`, `_ios`, `_web`, `_amd64`, `_arm64`, `_wasm32`, `_windows_amd64`).
- **`when`** — внутри файла: ветка выбирается при сборке, остальные не читаются вовсе, поэтому в них можно звать то, чего на этой платформе нет. Работает среди объявлений (процедуры, `import`, поля структуры) и в коде. Своего блока у `when` нет: объявленное внутри видно после него.

```k run
import "std:fmt"
import "std:build"

when build.os == "windows" {
    import windows "windows.h"

    fun nap(ms: int) { // windows.h — только там
        unsafe {
            windows.Sleep(u32(ms))
        }
    }
} else when build.os == "web" {
    fun nap(ms: int) {}
} else {
    fun nap(ms: int) {}
}

struct Input {
    keys: int
    when build.os == "android" || build.os == "web" {
        touches: int                           // поле — только там
    }
}

fun main() {
    nap(1)
    inp: Input
    when build.os != "android" && build.os != "web" {
        n := inp.keys + 1
    } else {
        n := inp.touches + 1
    }
    fmt.println("собрано для {build.os}/{build.arch}: {n}")
}
```

- В условии `when` — `build.os`, `build.arch`, строки, `true`, `false`, `== != && || !` и скобки; `import` не нужен.
- `if build.os == "android" { }` (с `import "std:build"`) тоже оставляет в программе только свою ветку, но проверяет обе — для кода, который есть везде.

Опечатка в имени системы была бы «ложью» везде — поэтому это ошибка:

**Ожидается ошибка компиляции**

```k error
fun main() {
    when build.os == "windos" {
    }
}
```

**Ожидается ошибка компиляции**

```k error
fun main() {
    n := 3
    when n > 1 {
    }
}
```

Аргументы, в том числе именованные, вычисляются слева направо в порядке записи;
получатель метода — первым, значения по умолчанию — после явных аргументов.
Составные литералы и операнды соблюдают тот же порядок; `&&`, `||`, `?:` ленивые.
Вид первого аргумента нельзя разрушить при вычислении следующего аргумента.
`size_of`, `align_of`, `offset_of` собственных типов допустимы в константах.
Нативные атрибуты внутри `when build.os == "linux"` действуют только для выбранной платформы.
Один C-файл, импортированный разными пакетами, линкуется один раз.
