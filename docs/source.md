# Как устроены исходники

Единый редактируемый файл — [lang/kontur.c](../lang/kontur.c). Комментарии
`//@file …` отмечают начало каждого раздела. В начале файла лежит
реализация компилятора на Контуре. Дальше идут нативные функции, встроенные
файлы и сгенерированная загрузочная секция.

| Что нужно найти | Где читать |
| --- | --- |
| Разбиение исходника на токены | [source/compiler/lexer.k](../source/compiler/lexer.k) |
| Проверка заимствований | [source/compiler/loans.k](../source/compiler/loans.k) |
| Генерация выражений на C | [source/compiler/c_expressions.k](../source/compiler/c_expressions.k) |
| Стандартная библиотека | [source/std/](../source/std/) |
| Нативный рантайм | [source/runtime/](../source/runtime/) |

Папка `source/` содержит копии разделов для чтения. При изменениях правьте
соответствующий раздел `lang/kontur.c`. Сборка использует этот файл.

## Самосборка

Из корня репозитория:

```sh
clang -O2 -pthread lang/kontur.c -lm -o lang/kontur
./lang/kontur self seed --check
./lang/kontur self build --cc clang --check -o ./kontur
./kontur self verify-ir
./kontur run examples/hello.k
```

При самосборке загрузочный компилятор переводит исходник на Контуре в C.
Следующее поколение повторяет перевод. Флаг `--check` сверяет оба результата.

Чтобы прочитать отдельный раздел или посмотреть промежуточный код:

```sh
./lang/kontur self file compiler/loans.k
./lang/kontur ir examples/loops.k --pretty --optimized
./lang/kontur c examples/loops.k
```
