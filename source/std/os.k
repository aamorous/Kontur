// std:os — аргументы программы, файлы, переменные окружения, выход.
//   text := os.read_file("level.txt")?
package os

import "std:temp"

// Аргументы: [0] — сама программа, дальше — что ей передали.
pub fun args() -> list[string] {
    xs: list[string]
    for i in 0..k_os_argc() {
        xs.push(k_os_arg(i))
    }
    return xs
}

// Буферизованный файл владеет дескриптором и закрывается при выходе из области.
// Передавайте &File для чтения/записи; присваивание перемещает владение.
pub struct File {
    handle: ptr[void]
    lock: File_Lock
}

enum File_Lock {
    None,
    Shared,
    Exclusive
}

pub enum Mode {
    Read,
    Write,
    Append,
    ReadWrite
}

pub enum Seek {
    Start,
    Current,
    End
}

file fun valid_path(path: &string) -> void or string {
    if path.len == 0 {
        return fail "os: пустой путь"
    }
    for i in 0..path.len {
        if path[i] == 0 {
            return fail "os: путь содержит нулевой байт"
        }
    }
    return ok
}

// Read/ReadWrite требуют существующий файл; Write заменяет его, Append дописывает.
pub fun open(path: &string, mode: Mode = Mode.Read) -> File or string {
    valid_path(path)?
    handle: ptr[void]
    failure: string
    if !k_io_open(path, int(mode), *handle, *failure) {
        return fail failure
    }
    return ok File{handle: handle}
}

@drop
file fun release(file: *File) {
    _ = close(*file)
}

// close идемпотентен. Явный вызов сообщает об ошибке отложенной записи.
pub fun close(file: *File) -> void or string {
    empty: ptr[void]
    if file.handle == empty {
        return ok
    }
    handle := file.handle
    file.handle = empty
    file.lock = File_Lock.None
    failure: string
    if !k_io_close(handle, *failure) {
        return fail failure
    }
    return ok
}

// Не ждёт освобождения файла. Режим блокировки сохраняется до close.
// Для общей блокировки достаточно открыть файл только для чтения.
pub fun lock_file(file: *File, exclusive: bool = true) -> void or string {
    mode := exclusive ? File_Lock.Exclusive : File_Lock.Shared
    if file.lock == mode {
        return ok
    }
    if file.lock != File_Lock.None {
        return fail "os.lock_file: нельзя менять режим блокировки"
    }
    failure: string
    if !k_io_lock_file(file.handle, exclusive, *failure) {
        return fail failure
    }
    file.lock = mode
    return ok
}

// До size байт; пустая строка при EOF (или size == 0). Бинарные нули сохраняются.
// На FIFO/терминале чтение может ждать size байт или EOF; для IPC — std:process.
pub fun read(file: *File, size: int = 65536) -> string or string {
    if size < 0 {
        return fail "os.read: отрицательный размер"
    }
    out: string
    failure: string
    if !k_io_read(file.handle, size, *out, *failure) {
        return fail failure
    }
    return ok out
}

// Прочитать до size байт с заданного смещения, сохранив позицию файла.
// После буферизованной записи сначала выполните flush.
pub fun read_at(file: &File, offset, size: int) -> string or string {
    out: string
    failure: string
    if !k_io_read_at(file.handle, offset, size, *out, *failure) {
        return fail failure
    }
    return ok out
}

// Записать все байты. Ошибки буферизованной записи также проверяются flush/close.
pub fun write(file: *File, data: &string) -> void or string {
    at := 0
    // Проверить закрытый файл даже при пустых данных.
    if data.len == 0 {
        written: int
        failure: string
        if !k_io_write(file.handle, data, *written, *failure) {
            return fail failure
        }
    }
    for at < data.len {
        written: int
        failure: string
        // Частичная запись может остановиться внутри UTF-8; здесь нужны байты.
        unsafe {
            if !k_io_write(file.handle, data[at..], *written, *failure) {
                return fail failure
            }
        }
        if written <= 0 || written > data.len - at {
            return fail "os.write: запись не продвинулась"
        }
        at += written
    }
    return ok
}

// Положение в байтах после перемещения. Отрицательное смещение допустимо от End.
pub fun seek(file: *File, offset: int, origin: Seek = Seek.Start) -> int or string {
    position: int
    failure: string
    if !k_io_seek(file.handle, offset, int(origin), *position, *failure) {
        return fail failure
    }
    return ok position
}

// Изменить размер открытого для записи файла, сохраняя текущую позицию.
pub fun resize(file: *File, size: int) -> void or string {
    failure: string
    if !k_io_resize(file.handle, size, *failure) {
        return fail failure
    }
    return ok
}

// durable дополнительно просит ОС синхронизировать файл на устройстве хранения.
// Браузер/WASI возвращают ошибку: fflush там не подтверждает постоянное хранение.
pub fun flush(file: *File, durable: bool = false) -> void or string {
    failure: string
    if !k_io_flush(file.handle, durable, *failure) {
        return fail failure
    }
    return ok
}

// Весь файл в строку. limit == 0 сохраняет прежний режим без заданного лимита.
// Лимит проверяется во время чтения, а не по размеру файла перед открытием.
pub fun read_file(path: &string, limit: int = 0) -> string or string {
    if limit < 0 {
        return fail "os.read_file: отрицательный лимит"
    }
    file := open(path)?
    text: string
    for {
        size := 65536
        if limit > 0 {
            remaining := limit - text.len
            // Один лишний байт отличает точный лимит от растущего/длинного файла.
            if remaining < size {
                size = remaining + 1
            }
        }
        chunk := read(*file, size)?
        if chunk.len == 0 {
            break
        }
        if limit > 0 && chunk.len > limit - text.len {
            return fail "os.read_file: файл превышает лимит"
        }
        text.push(chunk)
    }
    close(*file)?
    return ok text
}

// До 4096 байт из обычного файла текущего пользователя без доступа группы или других.
// На POSIX проверяется открытый дескриптор, символьная ссылка в конце пути запрещена.
pub fun read_secret(path: &string) -> string or string {
    valid_path(path)?
    out: string
    failure: string
    if !k_io_read_secret(path, *out, *failure) {
        return fail failure
    }
    return ok out
}

// Записать строку в файл (старое содержимое заменяется; файла не было — создаётся).
pub fun write_file(path: &string, data: &string) -> void or string {
    file := open(path, Mode.Write)?
    write(*file, data)?
    close(*file)?
    return ok
}

// Дописать в конец файла.
pub fun append_file(path: &string, data: &string) -> void or string {
    file := open(path, Mode.Append)?
    write(*file, data)?
    close(*file)?
    return ok
}

// Копирование блоками, с атомарной заменой цели. Исходник и цель могут совпадать.
// До публикации ошибка не меняет прежнюю цель; limit == 0 не задаёт лимита.
pub fun copy_file(from, to: &string, limit: int = 0) -> void or string {
    valid_path(to)?
    if limit < 0 {
        return fail "os.copy_file: отрицательный лимит"
    }
    source := open(from)?
    pending: string
    handle: ptr[void]
    failure: string
    if !k_io_temporary("{to}.tmp.XXXXXX", *pending, *handle, *failure) {
        return fail failure
    }
    defer {
        ignored: string
        _ = k_io_remove(&pending, *ignored)
    }
    target := File{handle: handle}
    total := 0
    for {
        size := 65536
        if limit > 0 && limit - total < size {
            size = limit - total + 1
        }
        chunk := read(*source, size)?
        if chunk.len == 0 {
            break
        }
        if limit > 0 && chunk.len > limit - total {
            return fail "os.copy_file: файл превышает лимит"
        }
        write(*target, &chunk)?
        total += chunk.len
    }
    close(*source)?
    close(*target)?
    if !k_io_replace(&pending, to, *failure) {
        return fail failure
    }
    return ok
}

// Переименовать путь с заменой существующей цели, если файловая система позволяет.
pub fun rename(from, to: &string) -> void or string {
    valid_path(from)?
    valid_path(to)?
    failure: string
    if !k_io_replace(from, to, *failure) {
        return fail failure
    }
    return ok
}

// Переименовать путь, только если цель ещё не существует.
pub fun rename_exclusive(from, to: &string) -> void or string {
    valid_path(from)?
    valid_path(to)?
    failure: string
    if !k_io_move_exclusive(from, to, *failure) {
        return fail failure
    }
    return ok
}

// Временный файл создаётся исключительно и рядом с целью, затем переименовывается.
// До публикации ошибка оставляет прежнюю цель; defer удаляет временный файл.
// При replace_existing=false публикация завершится ошибкой, если цель уже есть.
// При durable=true ошибка синхронизации каталога ПОСЛЕ публикации означает, что новые
// байты уже опубликованы, но подтверждение их сохранности получить не удалось.
pub fun write_atomic(path: &string, data: &string, durable: bool = false, replace_existing: bool = true) -> void or string {
    return write_atomic_stream(path, file -> {
        write(*file, data)?
    }, durable, replace_existing)
}

// Потоковая запись в соседний временный файл. При ошибке обработчика
// временный файл удаляется, существующий путь остаётся нетронутым.
pub fun write_atomic_stream(path: &string, produce: fun(*File) -> void or string, durable: bool = false, replace_existing: bool = true) -> void or string {
    valid_path(path)?
    if durable && !k_io_atomic_durable_supported() {
        return fail "os.write_atomic: синхронизация каталога на этой платформе не поддерживается"
    }
    pending: string
    handle: ptr[void]
    failure: string
    if !k_io_temporary("{path}.tmp.XXXXXX", *pending, *handle, *failure) {
        return fail failure
    }
    defer {
        ignored: string
        _ = k_io_remove(&pending, *ignored)
    }
    file := File{handle: handle}
    produce(*file)?
    flush(*file, durable)?
    close(*file)?
    if !k_io_publish(&pending, path, replace_existing, *failure) {
        return fail failure
    }
    if durable && !k_io_sync_directory(path_dir(path), *failure) {
        return fail failure
    }
    return ok
}

// Удалить файл (или пустую папку).
pub fun remove(path: &string) -> void or string {
    valid_path(path)?
    failure: string
    if !k_io_remove(path, *failure) {
        return fail failure
    }
    return ok
}

// Есть ли там файл или папка.
pub fun exists(path: &string) -> bool {
    return k_os_kind(path) != 0
}

// Папка ли это.
pub fun is_dir(path: &string) -> bool {
    return k_os_kind(path) == 2
}

// Переменная окружения: none, если её нет.
pub fun env(name: &string) -> string? {
    v: string
    if k_os_env(name, *v) {
        return v
    }
    return none
}

// Закончить программу с этим кодом (0 — всё хорошо). Напечатанное не теряется.
pub fun exit(code: int) {
    k_os_exit(code)
}

// Программу просят закончить: Ctrl+C или kill (SIGINT, SIGTERM). С первого вызова
// stopping() такая просьба не обрывает программу, а только делает stopping() true —
// программа сама доделывает (сохраняет, закрывает) и выходит. Второй Ctrl+C — выход сразу.
pub fun stopping() -> bool {
    return k_os_stopping()
}

// Что сказала запущенная программа.
pub struct Output {
    pub code: int                           // код выхода (0 — всё хорошо)
    pub stdout: string                         // её вывод
    pub stderr: string                         // её сообщения об ошибках
}

// Неудачный запуск сохраняет вывод и код процесса вместе с сообщением.
pub struct Run_Error {
    pub message: string
    pub output: Output
}

// Запустить программу и дождаться её: os.run("cc -O2 -o game game.c").
// Слова — через пробел; слово с пробелами — в кавычках: os.run("cp \"мой файл.txt\" копия.txt").
// Оболочки нет: * и | — просто символы. Программа ищется в PATH.
// Ошибка — если не запустилась или кончилась не с кодом 0; Run_Error хранит Output.
pub fun run(cmd: &string) -> Output or Run_Error {
    words: list[string]
    w := ("").clone()
    quoted := false
    has := false
    for c in &cmd {
        if c == '"' {
            quoted = !quoted
            has = true
        } else if (c == ' ' || c == '\t') && !quoted {
            if has {
                words.push((w.take()).clone())
            }
            has = false
        } else {
            w.push(c)
            has = true
        }
    }
    if has {
        words.push((w.take()).clone())
    }
    return run_list(&words)
}

// То же, со словами списком (когда они собраны в коде: в них могут быть пробелы и кавычки).
pub fun run_list(cmd: &list[string]) -> Output or Run_Error {
    output: Output
    if cmd.len == 0 {
        return fail Run_Error{message: "os.run: пустая команда", output: output}
    }
    all: string
    for arg in &cmd {
        all.push(arg)
        all.push("\0")
    }
    failure: string
    if !k_os_run_result(&all, *output.stdout, *output.stderr, *output.code, *failure) {
        return fail Run_Error{message: failure, output: output}
    }
    if output.code == 0 {
        return ok output
    }
    first := output.stderr.clone()
    for i in 0..first.len {
        if first[i] == '\n' {
            first = first[0..i].clone()
            break
        }
    }
    why := first.len > 0 ? "{cmd[0]}: код выхода {output.code}: {first}" : "{cmd[0]}: код выхода {output.code}"
    return fail Run_Error{message: why.clone(), output: output}
}

// Имена в папке (без «.» и «..»), по порядку. Путь к каждому — path_join(папка, имя).
pub fun list_dir(path: &string) -> list[string] or string {
    names: list[string]
    all: string
    failure: string
    if !k_os_list_dir_result(path, *all, *failure) {
        return fail failure
    }
    start := 0
    for i in 0..all.len {
        if all[i] == 0 {
            names.push(all[start..i].clone())
            start = i + 1
        }
    }
    return ok names
}

// Создать папку (уже есть — не ошибка).
pub fun make_dir(path: &string) -> void or string {
    failure: string
    if !k_os_make_dir_result(path, *failure) {
        return fail failure
    }
    return ok
}

// Путь из двух частей: path_join("levels", "1.json") — "levels/1.json".
pub fun path_join(a: &string, b: &string) -> string {
    if a.len == 0 {
        return (b).clone()
    }
    if b.len == 0 {
        return (a).clone()
    }
    if is_sep(a[a.len - 1]) {
        return "{a}{b}"
    }
    return "{a}/{b}"
}

// Имя в конце пути: "levels/1.json" — "1.json".
pub fun path_base(p: &string) -> &string {
    end := p.len
    for end > 1 && is_sep(p[end - 1]) {
        end -= 1
    }
    i := end
    for i > 0 && !is_sep(p[i - 1]) {
        i -= 1
    }
    return p[i..end]
}

// Папка пути: "levels/1.json" — "levels"; без папки — ".".
pub fun path_dir(p: &string) -> &string {
    i := p.len
    for i > 0 && !is_sep(p[i - 1]) {
        i -= 1
    }
    if i == 0 {
        return "."
    }
    for i > 1 && is_sep(p[i - 1]) {
        i -= 1
    }
    return p[0..i]
}

// Расширение с точкой: "1.json" — ".json"; нет — "".
pub fun path_ext(p: &string) -> &string {
    base := &path_base(p)
    i := base.len - 1
    for i > 0 {
        if base[i] == '.' {
            return base[i..base.len]
        }
        i -= 1
    }
    return ""
}

fun is_sep(b: u8) -> bool {
    return b == '/' || b == '\\'
}

@safe extern fun k_os_argc() -> int

@safe extern fun k_os_arg(i: int) -> string

@safe extern fun k_os_kind(path: &string) -> int

@safe extern fun k_os_env(name: &string, out: *string) -> bool

@safe extern fun k_os_exit(code: int)

@safe extern fun k_os_stopping() -> bool

@safe extern fun k_os_run_result(args: &string, out: *string, errout: *string, code: *int, failure: *string) -> bool

@safe extern fun k_os_list_dir_result(path: &string, out: *string, failure: *string) -> bool

@safe extern fun k_os_make_dir_result(path: &string, failure: *string) -> bool

@safe extern fun k_io_open(path: &string, mode: int, out: *ptr[void], failure: *string) -> bool

@safe extern fun k_io_close(handle: ptr[void], failure: *string) -> bool

@safe extern fun k_io_lock_file(handle: ptr[void], exclusive: bool, failure: *string) -> bool

@safe extern fun k_io_resize(handle: ptr[void], size: int, failure: *string) -> bool

@safe extern fun k_io_read_secret(path: &string, out: *string, failure: *string) -> bool

@safe extern fun k_io_read(handle: ptr[void], size: int, out: *string, failure: *string) -> bool

@safe extern fun k_io_read_at(handle: ptr[void], offset, size: int, out: *string, failure: *string) -> bool

@safe extern fun k_io_write(handle: ptr[void], data: &string, written: *int, failure: *string) -> bool

@safe extern fun k_io_seek(handle: ptr[void], offset: int, origin: int, position: *int, failure: *string) -> bool

@safe extern fun k_io_flush(handle: ptr[void], durable: bool, failure: *string) -> bool

@safe extern fun k_io_durable_supported() -> bool

@safe extern fun k_io_atomic_durable_supported() -> bool

@safe extern fun k_io_temporary(pattern: &string, path: *string, handle: *ptr[void], failure: *string) -> bool

@safe extern fun k_io_replace(source: &string, target: &string, failure: *string) -> bool

@safe extern fun k_io_move_exclusive(source: &string, target: &string, failure: *string) -> bool

@safe extern fun k_io_publish(source: &string, target: &string, replace_existing: bool, failure: *string) -> bool

@safe extern fun k_io_sync_directory(path: &string, failure: *string) -> bool

@safe extern fun k_io_remove(path: &string, failure: *string) -> bool
