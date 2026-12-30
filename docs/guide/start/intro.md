# Язык Контур

[Открыть в интерактивной книге](https://aamorous.github.io/Kontur/ru.html#top)

> Контур — компилируемый язык для приложений, игр и серверов. Компилятор проверяет типы и владение памятью, затем переводит код в C.

Сколько длится анимация? Измените число кадров и нажмите **Запустить**. Код выполняется в браузере.

```k run id=first-animation
import "std:fmt"

fun main() {
    frames := 180
    fps := 60
    seconds := f64(frames) / f64(fps)
    fmt.println("{seconds} с")
}
```

Начните с [первой программы](https://aamorous.github.io/Kontur/ru.html#start) или выберите [пример по задаче](https://aamorous.github.io/Kontur/ru.html#examples). Для работы с графикой есть [управление игроком](https://aamorous.github.io/Kontur/ru.html#player) и [шейдеры](https://aamorous.github.io/Kontur/ru.html#mobile-scene).
