## Паники

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#panics)

Паника — ошибка в программе, а не в данных: выход за границы, деление на ноль, `panic("...")`, проваленный `assert(условие)`. Программа останавливается и пишет, где и что; напечатанное до неё не теряется.

**Ожидается паника при запуске**

```k panic
import "std:fmt"

fun main() {
    fmt.println("до")
    hp := 0
    assert(hp > 0)
}
```

**В задаче** паника также завершает весь процесс с кодом 2. Это относится к `group`,
`thread` и панике внутри `lock`. Преобразования паники в `fail` нет. Ожидаемую ошибку
данных возвращают явно, после чего программу можно продолжать:

```k run
import "std:fmt"

fun load(name: string) -> int or string {
    if name == "битый" {
        return fail "битые данные"
    }
    return ok 7
}

fun main() {
    good := task load("целый")
    bad := task load("битый")
    switch result_value in good.wait() {
    case ok:
        value := result_value
        assert(value == 7)
        fmt.println("успех: {value}")
    case fail:
        reason := result_value
        panic(reason)
    }
    switch result_value_1 in bad.wait() {
    case ok:
        value := result_value_1
        panic("ожидалась ошибка")
    case fail:
        reason := result_value_1
        fmt.println("ошибка: {reason}")
    }
}
```

При панике стек не разматывается: `defer`, `@drop`, освобождение глобальных и mutex
не гарантируются. Прежнее поведение «остановить только задачу» больше не применяется.
**`on_panic`** вызывается перед выходом не более одного раза на процесс. Он подходит
для краткой диагностики; нельзя рассчитывать на доступность mutex или завершение
других задач. Паника внутри обработчика не вызывает его повторно.

**Ожидается паника при запуске**

```k panic
import "std:fmt"

fun on_panic(message: &string) {
    fmt.println("отчёт: {message}")
}

fun main() {
    hp: int[3]
    i := 4
    fmt.println("{hp[i]}")
}
```

В debug/dev-сборке Linux символизирует стек через `addr2line`. Android печатает
имя модуля и смещение внутри него: их можно передать `llvm-addr2line -f -e libmain.so`
из NDK, используя несжатую библиотеку с отладочной информацией от той же сборки.
На телефоне внешний `addr2line` не запускается; debug/shared работает начиная
с API 24 без зависимости от `posix_spawn` из API 28. Это не добавляет работу в обычный кадр.

Весь список паник — в [справочнике](https://aamorous.github.io/Kontur/ru.html#panic-ref).
