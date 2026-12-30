## Какие кадры опоздали

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#frame-report)

Пусть профайлер сохранил время работы GPU в микросекундах. При частоте 60 кадров в секунду на кадр есть около 16 667 мкс. Разберём строки журнала, посчитаем пропуски и сохраним наихудшее время.

```k run id=frame-report
import "std:fmt"
import "std:strings"

struct Report {
    late: int
    peak: int
}

fun analyze(lines: &list[string], fps: int) -> Report or string {
    if fps < 1 || fps > 240 {
        return fail "частота вне диапазона"
    }
    budget := 1000000 / fps
    report: Report
    for i, line in &lines {
        us := strings.parse_int(line) or return fail "нет времени в строке {i + 1}"
        if us < 0 {
            return fail "отрицательное время в строке {i + 1}"
        }
        if us > budget {
            report.late += 1
        }
        if us > report.peak {
            report.peak = us
        }
    }
    return ok report
}

fun main() {
    frames: list[string] = {"16000", "17880", "14000", "19000"}
    switch value in analyze(&frames, 60) {
    case ok:
        fmt.println("Опоздало {value.late} из {frames.len}")
        fmt.println("Худший кадр занял {value.peak} мкс")
    case fail:
        fmt.println(value)
    }
}
```

Функция читает список через `&list[string]`, поэтому в `main` по-прежнему доступна его длина. Переменная `value` имеет тип `Report` в успешной ветке и `string` в ветке ошибки. Список разобранных чисел создавать не пришлось.

Поменяйте частоту на 30. При тех же измерениях все кадры должны уложиться в бюджет. Затем замените второе число на `"?"` и проверьте, какую строку назовёт программа.

Для настоящего устройства оценивайте время CPU и GPU раздельно. Отдельный медленный кадр может совпасть с загрузкой ресурса. Механизм [динамического разрешения](https://aamorous.github.io/Kontur/ru.html#mobile-scene) учитывает серию последних измерений.
