# Примеры

Из корня репозитория, после сборки компилятора:

| Файл | Команда | Что посмотреть |
| --- | --- | --- |
| [hello.k](hello.k) | `./lang/kontur run examples/hello.k` | Точка входа и печать |
| [args.k](args.k) | `./lang/kontur run examples/args.k -- Контур` | Аргументы в `main` |
| [loops.k](loops.k) | `./lang/kontur run examples/loops.k` | Диапазон, условие и сумма |
| [results.k](results.k) | `./lang/kontur run examples/results.k` | `int or string`, `ok`, `fail` и разбор результата |
| [keyboard.k](keyboard.k) | Откройте браузерную песочницу и вставьте весь файл в редактор | W/S меняют позицию между вызовами обработчика |

В браузерном примере `main` выводит начальную позицию, а `kontur_on_key`
получает следующие нажатия. Откройте [лабиринт](https://kontur-language-lab-b26f602.frolickingbuttercup2.chatgpt.site/#web-maze),
если хотите посмотреть тот же механизм в игре.
