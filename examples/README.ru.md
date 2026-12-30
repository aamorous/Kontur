# Примеры

[English](README.md)

Из корня репозитория, после сборки компилятора:

| Файл | Команда | Что посмотреть |
| --- | --- | --- |
| [hello.k](hello.k) | `./lang/kontur run examples/hello.k` | Точка входа и печать |
| [tasks.k](tasks.k) | `./lang/kontur run examples/tasks.k` | Две задачи возвращают 9 и 16, программа печатает 25 |
| [Таблица лидеров по TCP](leaderboard_rpc/main.k) | `./lang/kontur run examples/leaderboard_rpc/main.k` | Клиент запрашивает тройку лидеров у локального сервера с таблицей в памяти. Измените `Top{limit: 3}`. |
| [Пьедестал](podium/main.k) | `./lang/kontur run examples/podium/main.k` | Измените цвета медалей или фрагментный шейдер. Понадобятся [инструменты для графики](../docs/install.ru.md#проект-с-движком). |
| [args.k](args.k) | `./lang/kontur run examples/args.k -- Контур` | Аргументы в `main` |
| [loops.k](loops.k) | `./lang/kontur run examples/loops.k` | Диапазон, условие и сумма |
| [results.k](results.k) | `./lang/kontur run examples/results.k` | `int or string`, `ok`, `fail` и разбор результата |
| [keyboard.k](keyboard.k) | Откройте браузерную песочницу и вставьте весь файл в редактор | W/S меняют позицию между вызовами обработчика |

В браузерном примере `main` выводит начальную позицию, а `kontur_on_key`
получает следующие нажатия. Откройте [лабиринт](https://aamorous.github.io/Kontur/ru.html#web-maze),
если хотите посмотреть тот же механизм в игре.
