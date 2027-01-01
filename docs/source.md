# Как устроены исходники

Правьте файлы в [source/](../source/). Команда `./kontur self pack` из корня репозитория собирает из них [kontur.c](../kontur.c). В этот файл входят компилятор, нативный код, рантайм, стандартная библиотека, движок и загрузочная секция на C. Для первой сборки достаточно этого файла и компилятора C.

| Что нужно найти | Где читать |
| --- | --- |
| Разбиение исходника на токены | [source/compiler/lexer.k](../source/compiler/lexer.k) |
| Проверка заимствований | [source/compiler/loans.k](../source/compiler/loans.k) |
| Генерация выражений на C | [source/compiler/c_expressions.k](../source/compiler/c_expressions.k) |
| Стандартная библиотека | [source/std/](../source/std/) |
| Нативный рантайм | [source/runtime/](../source/runtime/) |
| Работа с ОС | [native.c](../source/compiler/native.c) |
| Движок и шейдеры | [engine](../source/engine/) и [shaders](../source/engine/assets/shaders/) |
| Упаковка в один файл | [self_pack.k](../source/compiler/self_pack.k) и [kontur.c.in](../source/kontur.c.in) |

Для нового модуля добавьте в шаблон `//@include путь` и следующей строкой `//@end`. Путь отсчитывается от папки `source/`. Для двоичных ресурсов в шаблоне добавьте к пути суффикс `.base64`. В Git отправляйте правки вместе с обновлённым `kontur.c`.

## Самосборка

Проверьте сборку из корня репозитория.

```sh
clang -O2 -pthread kontur.c -lm -o kontur
./kontur self pack --check
./kontur self seed --check
./kontur self build --cc clang --check -o kontur-next
./kontur-next self verify-ir
./kontur-next run examples/hello.k
```

При самосборке загрузочный компилятор переводит исходник на Контуре в C.
Следующее поколение повторяет перевод. Флаг `--check` сверяет оба результата.

Для получения C-файла без движка запустите `./kontur self pack --minimal`. Он появится в `.build/minimal/kontur.c`. Команда `./kontur self build --minimal --cc clang -o kontur-mini` сразу собирает уменьшенный исполняемый файл. Нативная программа получает права запустившего её процесса. Для чужого кода нужны изоляция компиляции и изоляция запуска.

## Просмотр разделов и промежуточного кода

```sh
./kontur self file compiler/loans.k
./kontur ir examples/loops.k --pretty --optimized
./kontur c examples/loops.k
```
