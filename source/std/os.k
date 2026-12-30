// std:os provides program arguments, files, environment variables and process exit.
//   text := os.read_file("level.txt")?
package os

import "std:temp"

// Element 0 names the program. User arguments start at index 1.
pub fun args() -> list[string] {
    xs: list[string]
    for i in 0..k_os_argc() {
        xs.push(k_os_arg(i))
    }
    return xs
}

// A buffered file owns its descriptor and closes it on scope exit.
// read and write take *File. read_at takes &File. Assignment transfers ownership.
pub struct File {
    handle: ptr[void]
    lock: File_Lock
}

enum File_Lock {
    None
    Shared
    Exclusive
}

pub enum Mode {
    Read
    Write
    Append
    ReadWrite
}

pub enum Seek {
    Start
    Current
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

// Read and ReadWrite require an existing file. Write replaces it and Append adds data at the end.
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

// Repeated close calls are safe. Explicit close reports delayed write errors.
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

// Try to lock without waiting. Hold the lock until close.
// Read access suffices for a shared lock.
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

// Read up to size bytes, preserving NULs. Return an empty string at EOF or when size == 0.
// Reading a FIFO or terminal can block until size bytes or EOF. Use std:process for IPC.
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

// Read up to size bytes at a given offset without changing the file position.
// Call flush after buffered writes before reading at an offset.
pub fun read_at(file: &File, offset, size: int) -> string or string {
    out: string
    failure: string
    if !k_io_read_at(file.handle, offset, size, *out, *failure) {
        return fail failure
    }
    return ok out
}

// Write every byte. Also check flush or close for buffered write failures.
pub fun write(file: *File, data: &string) -> void or string {
    at := 0
    // Check for a closed file even if the input is empty.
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
        // A partial write may stop inside a UTF-8 sequence. Advance by bytes.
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

// Return the new byte position. Seeking from End permits negative offsets.
pub fun seek(file: *File, offset: int, origin: Seek = Seek.Start) -> int or string {
    position: int
    failure: string
    if !k_io_seek(file.handle, offset, int(origin), *position, *failure) {
        return fail failure
    }
    return ok position
}

// Resize a writable file without moving the current position.
pub fun resize(file: *File, size: int) -> void or string {
    failure: string
    if !k_io_resize(file.handle, size, *failure) {
        return fail failure
    }
    return ok
}

// With durable set, also ask the OS to synchronize the file to storage.
// Browsers and WASI report an error because fflush cannot guarantee persistence there.
pub fun flush(file: *File, durable: bool = false) -> void or string {
    failure: string
    if !k_io_flush(file.handle, durable, *failure) {
        return fail failure
    }
    return ok
}

// Read the whole file into a string. A limit of zero keeps the unbounded behavior.
// Enforce the limit as bytes arrive, even if the file changes size after opening.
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
            // One extra byte distinguishes an exact fit from an oversized or growing file.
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

// Read up to 4096 bytes from a regular file owned and accessible only by the current user.
// On POSIX, check the open descriptor and reject a symbolic link as the last path component.
pub fun read_secret(path: &string) -> string or string {
    valid_path(path)?
    out: string
    failure: string
    if !k_io_read_secret(path, *out, *failure) {
        return fail failure
    }
    return ok out
}

// Write a string to a file, creating it or replacing its previous contents.
pub fun write_file(path: &string, data: &string) -> void or string {
    file := open(path, Mode.Write)?
    write(*file, data)?
    close(*file)?
    return ok
}

// Append to the end of the file.
pub fun append_file(path: &string, data: &string) -> void or string {
    file := open(path, Mode.Append)?
    write(*file, data)?
    close(*file)?
    return ok
}

// Copy in chunks and atomically replace the destination. The paths may be identical.
// A failure before publication leaves the destination intact. A zero limit allows any size.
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

// Rename and replace an existing destination where supported by the filesystem.
pub fun rename(from, to: &string) -> void or string {
    valid_path(from)?
    valid_path(to)?
    failure: string
    if !k_io_replace(from, to, *failure) {
        return fail failure
    }
    return ok
}

// Rename only if the destination does not exist.
pub fun rename_exclusive(from, to: &string) -> void or string {
    valid_path(from)?
    valid_path(to)?
    failure: string
    if !k_io_move_exclusive(from, to, *failure) {
        return fail failure
    }
    return ok
}

// Create an exclusive temporary file beside the destination, then rename it.
// On failure before publication, defer removes the temporary file and preserves the destination.
// With replace_existing=false, publication fails if the destination already exists.
// With durable=true, a directory sync error after the rename means the new data
// is already visible, but the OS could not confirm that it reached storage.
pub fun write_atomic(path: &string, data: &string, durable: bool = false, replace_existing: bool = true) -> void or string {
    return write_atomic_stream(path, file -> {
        write(*file, data)?
    }, durable, replace_existing)
}

// Stream into a temporary file beside the destination. If the callback fails,
// remove the temporary file and leave the original path intact.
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

// Remove a file or an empty directory.
pub fun remove(path: &string) -> void or string {
    valid_path(path)?
    failure: string
    if !k_io_remove(path, *failure) {
        return fail failure
    }
    return ok
}

// Check whether a file or directory exists.
pub fun exists(path: &string) -> bool {
    return k_os_kind(path) != 0
}

// Check whether this path is a directory.
pub fun is_dir(path: &string) -> bool {
    return k_os_kind(path) == 2
}

// Look up an environment variable or return none if absent.
pub fun env(name: &string) -> string? {
    v: string
    if k_os_env(name, *v) {
        return v
    }
    return none
}

// Flush printed output and exit with the given status. Zero means success.
pub fun exit(code: int) {
    k_os_exit(code)
}

// Check whether Ctrl+C or a signal (SIGINT, SIGTERM) requested shutdown.
// After the first call to stopping(), a request sets a flag so the program
// can save, close and exit cleanly. A second Ctrl+C exits immediately.
pub fun stopping() -> bool {
    return k_os_stopping()
}

// Output captured from a child process.
pub struct Output {
    pub code: int                           // exit status, zero for success
    pub stdout: string                         // standard output
    pub stderr: string                         // standard error
}

// A failed command preserves its output and status alongside the error message.
pub struct Run_Error {
    pub message: string
    pub output: Output
}

// Run a program and wait for it, e.g. os.run("cc -O2 -o game game.c").
// Quote arguments containing spaces, e.g. os.run("cp \"my file.txt\" copy.txt").
// Look up the program on PATH. No shell interprets symbols such as * or |.
// Launch failure or a nonzero status returns a Run_Error containing the Output.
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

// Pass arguments as a list to preserve literal spaces and quotes.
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

// Sorted directory entries excluding "." and "..". Use path_join(dir, name) for full paths.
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

// Create a directory. An existing directory counts as success.
pub fun make_dir(path: &string) -> void or string {
    failure: string
    if !k_os_make_dir_result(path, *failure) {
        return fail failure
    }
    return ok
}

// Join two path components. path_join("levels", "1.json") yields "levels/1.json".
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

// Return the last path component, e.g. "1.json" for "levels/1.json".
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

// Return the parent directory, e.g. "levels" for "levels/1.json", or "." for a bare filename.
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

// Return the extension including its dot, e.g. ".json", or "" if there is none.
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
