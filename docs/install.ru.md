# Установка и проверка

[English](install.md) · [Контур](../README.ru.md)

Чтобы получать сообщения на русском, используйте `./kontur --lang ru check examples/hello.k` или установите переменную окружения `KONTUR_LANG=ru`.

## Сборка из одного файла

Если установлены Clang и системные заголовки C, скачайте [kontur.c](https://raw.githubusercontent.com/aamorous/Kontur/main/kontur.c) в пустой каталог. В Linux и macOS выполните

```sh
clang -O2 -pthread kontur.c -lm -o kontur
./kontur test
```

Оставьте `kontur.c` рядом с программой. При первом запуске Контур соберёт рабочий компилятор и сохранит его в кеше. Для правок языка и запуска примеров скачайте весь репозиторий.

## macOS

Если Clang ещё не установлен, выполните `xcode-select --install` и дождитесь завершения установки. Затем выполните из нового каталога:

```sh
git clone https://github.com/aamorous/Kontur.git
cd Kontur
clang -O2 -pthread kontur.c -lm -o kontur
./kontur self install
./kontur run examples/hello.k
```

После установки откройте новый терминал. Команда `kontur` доступна из любого каталога. При первом запуске загрузочный компилятор может собрать рабочую версию и сохранить её в кэше.

## Linux

Установите Clang, Git и системные заголовки C с помощью менеджера пакетов вашей системы. Из корня клона:

```sh
clang -O2 -pthread kontur.c -lm -o kontur
./kontur self install
./kontur build examples/hello.k -o ./hello
./hello
```

На Linux первый компилятор также можно собрать через GCC. Для сборки нативных релизов Контур использует проверки Clang.

## Kontur Mini со встроенным TinyCC для Linux x86-64

Для первой сборки установите Clang, системные заголовки и библиотеки C, Make, binutils, curl, tar и gzip. Пакет xz-utils ускорит сборку. С ним для сжатия стандартной библиотеки не придётся собирать полный компилятор.

```sh
clang -O0 -pthread kontur.c -lm -o kontur
./kontur self build --minimal --with-tcc
./kontur-mini run examples/tasks.k
./kontur-mini build examples/hello.k -o hello
./hello
```

Если `kontur` уже собран из текущей версии, начните со второй команды. Только флаг `--with-tcc` запускает загрузку [исходников TinyCC](https://codeload.github.com/TinyCC/tinycc/tar.gz/f830a1697e159056b75de40a60464bc43ee670a3). Контур проверяет SHA-256 перед распаковкой, сохраняет архив в `KONTUR_CACHE/tinycc` и статически подключает libtcc. Для сборки без сети укажите в `KONTUR_TCC_ARCHIVE` путь к этому архиву. Проверка суммы останется обязательной.

На совместимую машину с Linux x86-64 достаточно перенести один файл `kontur-mini`. В системе нужны glibc и её файлы для разработки (`libc6-dev` в Debian и Ubuntu). При запуске ничего не скачивается. В режиме разработки команды `run` и `build` используют TinyCC. Компилятор временно извлекает встроенные заголовки и библиотеку в отдельный закрытый каталог и удаляет его после сборки. Программа запускается отдельным процессом. Команда `./kontur-mini info` показывает выбранный компилятор. Указанные явно `--cc`, `KONTUR_CC` и `CC` имеют приоритет.

Для оптимизированного релиза используйте `./kontur-mini build examples/hello.k --release --cc clang`. Clang нужен также для проверок LLVM, анализа нативных импортов, санитайзеров, ассемблерных вставок и программ с `#verify`. TinyCC отклоняет неподдерживаемые проверки. Проверить работу без внешних компиляторов в PATH можно командой `./kontur-mini run tests/mini/embedded.k -- ./kontur-mini` из корня репозитория.

У дочернего процесса остаются права пользователя. Для чужого кода по отдельности изолируйте компиляцию и выполнение, ограничьте доступ к файлам и сети, очистите окружение и задайте лимиты времени, памяти, числа процессов и объёма вывода. Перед распространением сборки с TinyCC прочтите [условия](../third_party/README.md).

## Windows

Установите Git и MinGW-w64 для x64 с GCC и Clang. Откройте терминал, в котором эти инструменты доступны через PATH. После клонирования репозитория перейдите в его корневую папку и выполните

```powershell
gcc -O2 -pthread kontur.c -lm -o kontur.exe
.\kontur.exe --lang ru run examples/tasks.k
```

Пример выведет `25`.

## Проект с движком

Шаблон можно посмотреть командой `./kontur init --engine --print`. Для создания папки с файлом `main.k` выполните `./kontur init --engine cube`.

Для OpenGL и Vulkan один раз выполните команду ниже. Понадобятся `curl`, CMake 3.22.1 или новее, компилятор C++17, Make или Ninja и Python 3.

```sh
./kontur setup shaders
```

На Windows запустите `.\kontur.exe setup shaders`. Если используете MinGW-w64 с `mingw32-make`, сначала задайте в PowerShell `$env:CMAKE_GENERATOR = "MinGW Makefiles"`.

Контур скачивает исходники фиксированных версий из [glslang](https://github.com/KhronosGroup/glslang), [SPIRV-Tools](https://github.com/KhronosGroup/SPIRV-Tools), [SPIRV-Headers](https://github.com/KhronosGroup/SPIRV-Headers) и [SPIRV-Cross](https://github.com/KhronosGroup/SPIRV-Cross), сверяет SHA-256 каждого архива и собирает четыре утилиты в пользовательском кэше. Первая сборка может занять десятки минут. При повторной установке Контур проверяет и использует готовый комплект. Обычная сборка проекта ничего для шейдеров не скачивает.

- `kontur setup shaders --check` проверяет файлы, запускает все четыре утилиты без сети и печатает путь к ним.
- `kontur setup shaders --remove` удаляет только комплект Контура для текущей платформы. Системные утилиты сохраняются.

[Шейдеры движка](../source/engine/assets/shaders/) входят в поставку как файлы на Контуре. Инструменты устанавливаются в `shader-tools/khronos/<ос>-<архитектура>/bin` внутри `KONTUR_CACHE`. По умолчанию кеш находится в `~/.cache/kontur` на Linux и macOS (или в `$XDG_CACHE_HOME/kontur`) и в `%LOCALAPPDATA%\kontur` на Windows.

Если в PATH уже есть `glslangValidator`, `spirv-opt`, `spirv-val` и `spirv-cross`, установку можно пропустить. В `KONTUR_SHADERC` можно указать путь к совместимому `kontur-shaderc`. Для WebGPU, Direct3D и Metal могут понадобиться [дополнительные инструменты](https://aamorous.github.io/Kontur/graphics/SHADERS.html#инструменты-и-форматы).

В Debian и Ubuntu для шаблона с OpenGL также нужны заголовки X11, XInput, XRandR, OpenGL и ALSA. Установите `libx11-dev`, `libxi-dev`, `libxrandr-dev`, `libgl-dev` и `libasound2-dev`.

Проверьте проект командой `./kontur check cube/main.k`. Команда `./kontur run cube` откроет окно. Для этого нужен работающий графический драйвер.

## Проверка установки

После сборки запустите из корня репозитория

```sh
./kontur test
```

В этом выпуске команда запускает [три встроенных теста](../source/runtime/smoke.k).
Они проверяют множественное присваивание при свёртке констант, целочисленную
математику на границах диапазона, сортировку списка и чтение строк.
Успешный прогон завершается сообщением `3 tests, 0 failed` или `3 тестов, не прошло: 0`.

По умолчанию на компьютере используются ASan и UBSan. На macOS проверка
утечек по умолчанию отключена для совместимости с Apple Clang. Если вы
уже задали `ASAN_OPTIONS`, команда сохранит ваши настройки. Для запуска
без санитайзеров выполните `./kontur test --plain`.

Путь к файлу или каталогу можно передать явно. Дополнительные проверки
компилятора и стандартной библиотеки находятся в [tests/regressions](../tests/regressions/).

```sh
./kontur test tests/regressions --strict-c
./kontur test tests/regressions --plain --strict-c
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

- [kontur.c](../kontur.c) — полный исходник компилятора с загрузочной секцией, рантаймом, стандартной библиотекой, сборщиком и встроенным движком.
- [source/](../source/) — исходники компилятора, рантайма, стандартной библиотеки и движка. После правок запустите `./kontur self pack` из корня репозитория.
- [source/web/](../source/web/) — загрузчик и обработчик выполнения Kontur Web.
- [docs/](../docs/) — интерактивная книга. Для работы без сети откройте `docs/ru.html` после скачивания репозитория. Оставьте `kontur-web.js` рядом с ним.
- [examples/](../examples/) — небольшие самостоятельные программы.

В выпуск входят исходники. Дополнительные пакеты SDK, готовые бинарники платформ и отдельные приложения поставляются отдельно. Для обычных примеров выше достаточно Clang.

## Лицензия

Оригинальные исходники Контура распространяются по [Apache License 2.0](../LICENSE). Сторонние компоненты сохраняют свои условия. [Уведомления и тексты лицензий](../third_party/)
