# Язык Контур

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

Начните с [первой программы](https://aamorous.github.io/kontur-lang/#start) или выберите [пример по задаче](https://aamorous.github.io/kontur-lang/#examples). Для работы с графикой есть [управление игроком](https://aamorous.github.io/kontur-lang/#player) и [шейдеры](https://aamorous.github.io/kontur-lang/#mobile-scene).
