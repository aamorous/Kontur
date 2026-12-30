<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/kontur-dark.svg">
    <img src="docs/assets/kontur-light.svg" width="262" alt="Kontur">
  </picture>

  **Компилируемый язык для приложений, игр и серверов.**

  [Попробовать](https://aamorous.github.io/Kontur/ru.html#web-maze) · [Книга](https://aamorous.github.io/Kontur/ru.html) · [Установка](docs/install.ru.md) · [Примеры](examples/README.ru.md) · [Замеры](benchmarks/tasks/) · [English](README.md)
</div>

## Зачем Контур?

- **Управлять памятью.** Компилятор проверяет, кто может читать и менять данные. Сборщика мусора нет.
- **Выполнять работу параллельно.** Запустите задачу через `task`, дождитесь результата или передайте значения через канал.
- **Писать игру на одном языке.** Игровую логику и шейдеры можно написать на Контуре. Компилятор соберёт их вместе с движком.

```k
import "std:fmt"

fun square(n: int) -> int = n * n

fun main() {
    left := task square(3)
    right := task square(4)
    fmt.println(left.wait() + right.wait())
}
```

[Запустить пример](https://aamorous.github.io/Kontur/ru.html#task-example) · [Сравнить задачи с Go, Java, Elixir и Gleam](benchmarks/tasks/)

## Первый запуск

Если установлены Git и Clang, на Linux или macOS выполните

```sh
git clone https://github.com/aamorous/Kontur.git
cd Kontur
clang -O2 -pthread lang/kontur.c -lm -o lang/kontur
./lang/kontur --lang ru run examples/tasks.k
```

Пример напечатает `25`. Для сообщений на русском в следующих запусках задайте `KONTUR_LANG=ru`.

[Устройство компилятора](docs/source.md) · [Главы на GitHub](docs/doc.md) · [Apache 2.0](LICENSE) · [Сторонние компоненты](third_party/)
