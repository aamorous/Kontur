# Установка и проверка

[English](install.md) · [Контур](../README.ru.md)

Чтобы получать сообщения на русском, используйте `./lang/kontur --lang ru check examples/hello.k` или установите переменную окружения `KONTUR_LANG=ru`.

## macOS

Если Clang ещё не установлен, выполните `xcode-select --install` и дождитесь завершения установки. Затем выполните из нового каталога:

```sh
git clone https://github.com/aamorous/Kontur.git
cd Kontur
clang -O2 -pthread lang/kontur.c -lm -o lang/kontur
./lang/kontur self install
./lang/kontur run examples/hello.k
```

После установки откройте новый терминал. Команда `kontur` доступна из любого каталога. При первом запуске загрузочный компилятор может собрать рабочую версию и сохранить её в кэше.

## Linux

Установите Clang, Git и системные заголовки C с помощью менеджера пакетов вашей системы. Из корня клона:

```sh
clang -O2 -pthread lang/kontur.c -lm -o lang/kontur
./lang/kontur self install
./lang/kontur build examples/hello.k -o ./hello
./hello
```

На Linux первый компилятор также можно собрать через GCC. Для сборки нативных релизов Контур использует проверки Clang.

## Windows

Установите Git и MinGW-w64 для x64 с GCC и Clang. Откройте терминал, в котором эти инструменты доступны через PATH. После клонирования репозитория перейдите в его корневую папку и выполните

```powershell
gcc -O2 -pthread lang/kontur.c -lm -o lang/kontur.exe
.\lang\kontur.exe --lang ru run examples/tasks.k
```

Пример выведет `25`.

## Проект с движком

Шаблон можно посмотреть командой `./lang/kontur init --engine --print`. Для создания папки с файлом `main.k` выполните `./lang/kontur init --engine cube`.

Для OpenGL и Vulkan один раз выполните команду ниже. Понадобятся `curl`, CMake 3.22.1 или новее, компилятор C++17, Make или Ninja и Python 3.

```sh
./lang/kontur setup shaders
```

На Windows запустите `.\lang\kontur.exe setup shaders`. Если используете MinGW-w64 с `mingw32-make`, сначала задайте в PowerShell `$env:CMAKE_GENERATOR = "MinGW Makefiles"`.

Контур скачивает исходники фиксированных версий из [glslang](https://github.com/KhronosGroup/glslang), [SPIRV-Tools](https://github.com/KhronosGroup/SPIRV-Tools), [SPIRV-Headers](https://github.com/KhronosGroup/SPIRV-Headers) и [SPIRV-Cross](https://github.com/KhronosGroup/SPIRV-Cross), сверяет SHA-256 каждого архива и собирает четыре утилиты в пользовательском кэше. Первая сборка может занять десятки минут. При повторной установке Контур проверяет и использует готовый комплект. Обычная сборка проекта ничего для шейдеров не скачивает.

- `kontur setup shaders --check` проверяет файлы и запускает все четыре утилиты без сети.
- `kontur setup shaders --remove` удаляет только комплект Контура для текущей платформы. Системные утилиты сохраняются.

Если в PATH уже есть `glslangValidator`, `spirv-opt`, `spirv-val` и `spirv-cross`, установку можно пропустить. В `KONTUR_SHADERC` можно указать путь к совместимому `kontur-shaderc`. Для WebGPU, Direct3D и Metal могут понадобиться [дополнительные инструменты](https://aamorous.github.io/Kontur/graphics/SHADERS.html#инструменты-и-форматы).

В Debian и Ubuntu для шаблона с OpenGL также нужны заголовки X11, XInput, XRandR, OpenGL и ALSA. Установите `libx11-dev`, `libxi-dev`, `libxrandr-dev`, `libgl-dev` и `libasound2-dev`.

Проверьте проект командой `./lang/kontur check cube/main.k`. Команда `./lang/kontur run cube` откроет окно. Для этого нужен работающий графический драйвер.

## Проверка установки

После сборки запустите из корня репозитория

```sh
./lang/kontur test
```

В этом выпуске команда запускает [три встроенных теста](../source/runtime/smoke.k).
Они проверяют множественное присваивание при свёртке констант, целочисленную
математику на границах диапазона, сортировку списка и чтение строк.
Успешный прогон завершается сообщением `3 tests, 0 failed` или `3 тестов, не прошло: 0`.

По умолчанию на компьютере используются ASan и UBSan. На macOS проверка
утечек по умолчанию отключена для совместимости с Apple Clang. Если вы
уже задали `ASAN_OPTIONS`, команда сохранит ваши настройки. Для запуска
без санитайзеров выполните `./lang/kontur test --plain`.

Путь к файлу или каталогу можно передать явно. Дополнительные проверки
компилятора и стандартной библиотеки находятся в [tests/regressions](../tests/regressions/).

```sh
./lang/kontur test tests/regressions --strict-c
./lang/kontur test tests/regressions --plain --strict-c
```

## Первая программа

```k
import "std:fmt"

fun main() {
    fmt.println("Hello, Kontur!")
}
```

Остальные примеры показывают [аргументы](../examples/args.k), [условия и циклы](../examples/loops.k), [обработку ошибок](../examples/results.k) и [ввод с клавиатуры в браузере](../examples/keyboard.k).

## Что в репозитории

- [lang/kontur.c](../lang/kontur.c) — полный исходник компилятора с загрузочной секцией, рантаймом, стандартной библиотекой, сборщиком и встроенным движком.
- [source/](../source/) — модули компилятора, рантайма и стандартной библиотеки, разложенные по файлам для чтения.
- [lang/web/](../lang/web/) — загрузчик и обработчик выполнения Kontur Web.
- [docs/](../docs/) — интерактивная книга. Для работы без сети откройте `docs/ru.html` после скачивания репозитория. Оставьте `kontur-web.js` рядом с ним.
- [examples/](../examples/) — небольшие самостоятельные программы.

В выпуск входят исходники. Дополнительные пакеты SDK, готовые бинарники платформ и отдельные приложения поставляются отдельно. Для обычных примеров выше достаточно Clang.

## Лицензия

Оригинальные исходники Контура распространяются по [Apache License 2.0](../LICENSE). Сторонние компоненты сохраняют свои условия. [Уведомления и тексты лицензий](../third_party/)
