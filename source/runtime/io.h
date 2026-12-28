/* std:os filesystem primitives. Public policies and transfer loops live in os.k.
 * Included after runtime/k.h; no generated Kontur structure crosses this ABI. */
#ifndef KONTUR_IO_H
#define KONTUR_IO_H

#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if defined(_WIN32)
#include <fcntl.h>
#include <io.h>
#include <wchar.h>
#include <windows.h>
#else
#include <fcntl.h>
#if !defined(__EMSCRIPTEN__) && !defined(__wasi__) && !defined(__XCC)
#include <sys/file.h>
#endif
#include <sys/stat.h>
#include <unistd.h>
#if defined(__linux__)
#include <sys/syscall.h>
#endif
#endif

static K_UNUSED bool k_io_error(const char *operation, k_str path, int code, k_String *failure) {
    return k_result_status(k_os_error(operation, path, code ? code : EIO), failure);
}

static K_UNUSED bool k_io_message(const char *message, k_String *failure) {
    k_String_drop(failure);
    *failure = k_String_from(k_str_from_c((const u8 *)message));
    return false;
}

#if defined(_WIN32)
static wchar_t *k_io_wpath(k_str path, k_String *failure) {
    if (path.len <= 0 || path.len > INT_MAX) {
        k_io_message("os: invalid UTF-8 path length", failure);
        return NULL;
    }
    int count = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (const char *)path.ptr, (int)path.len, NULL, 0);
    if (!count) {
        k_io_message("os: path is not valid UTF-8", failure);
        return NULL;
    }
    wchar_t *wide = (wchar_t *)malloc(((size_t)count + 1) * sizeof(wchar_t));
    if (!wide) {
        k_io_error("path allocation", path, ENOMEM, failure);
        return NULL;
    }
    if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, (const char *)path.ptr, (int)path.len, wide, count)) {
        free(wide);
        k_io_message("os: path is not valid UTF-8", failure);
        return NULL;
    }
    wide[count] = 0;
    return wide;
}

static bool k_io_win_error(const char *operation, DWORD code, k_String *failure) {
    char text[160];
    snprintf(text, sizeof text, "%s: Windows error %lu", operation, (unsigned long)code);
    return k_io_message(text, failure);
}
#endif

static K_UNUSED bool k_io_open(k_str path, k_int mode, void **out, k_String *failure) {
    *out = NULL;
    if (mode < 0 || mode > 3)
        return k_io_message("os.open: invalid mode", failure);
    FILE *file;
#if defined(_WIN32)
    const wchar_t *modes[] = {L"rbN", L"wbN", L"abN", L"r+bN"};
    wchar_t *wide = k_io_wpath(path, failure);
    if (!wide)
        return false;
    file = _wfopen(wide, modes[mode]);
    int code = errno;
    free(wide);
#else
    const char *modes[] = {"rb", "wb", "ab", "r+b"};
    char *name = k_os_cpath(path);
    file = fopen(name, modes[mode]);
    int code = errno;
    free(name);
#endif
    if (!file)
        return k_io_error(mode == 0 ? "не открывается" : "не открывается для записи", path, code, failure);
#if !defined(_WIN32) && !defined(__EMSCRIPTEN__) && !defined(__wasi__) && !defined(__XCC)
    if (fcntl(fileno(file), F_SETFD, FD_CLOEXEC) != 0) {
        code = errno;
        fclose(file);
        return k_io_error("open flags", path, code, failure);
    }
#endif
    *out = file;
    return true;
}

static K_UNUSED bool k_io_close(void *handle, k_String *failure) {
    if (!handle)
        return true;
    return fclose((FILE *)handle) == 0 || k_io_error("close", (k_str){0}, errno, failure);
}

static K_UNUSED bool k_io_lock_file(void *handle, bool exclusive, k_String *failure) {
    if (!handle)
        return k_io_message("os.lock_file: file is closed", failure);
#if defined(_WIN32)
    HANDLE file = (HANDLE)_get_osfhandle(_fileno((FILE *)handle));
    BY_HANDLE_FILE_INFORMATION info;
    if (GetFileType(file) != FILE_TYPE_DISK)
        return k_io_message("os.lock_file: expected a regular file", failure);
    if (!GetFileInformationByHandle(file, &info))
        return k_io_win_error("os.lock_file", GetLastError(), failure);
    if (info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)
        return k_io_message("os.lock_file: expected a regular file", failure);
    OVERLAPPED at = {0};
    DWORD flags = LOCKFILE_FAIL_IMMEDIATELY | (exclusive ? LOCKFILE_EXCLUSIVE_LOCK : 0);
    if (!LockFileEx(file, flags, 0, MAXDWORD, MAXDWORD, &at)) {
        DWORD code = GetLastError();
        if (code == ERROR_LOCK_VIOLATION)
            return k_io_message("os.lock_file: file is already locked", failure);
        return k_io_win_error("os.lock_file", code, failure);
    }
#elif defined(LOCK_NB)
    int descriptor = fileno((FILE *)handle);
    struct stat info;
    if (fstat(descriptor, &info) != 0)
        return k_io_error("os.lock_file", (k_str){0}, errno, failure);
    if (!S_ISREG(info.st_mode))
        return k_io_message("os.lock_file: expected a regular file", failure);
    if (flock(descriptor, (exclusive ? LOCK_EX : LOCK_SH) | LOCK_NB) != 0) {
        int code = errno;
        if (code == EWOULDBLOCK || code == EAGAIN)
            return k_io_message("os.lock_file: file is already locked", failure);
        return k_io_error("os.lock_file", (k_str){0}, code, failure);
    }
#else
    (void)exclusive;
    return k_io_message("os.lock_file: unavailable on this platform", failure);
#endif
    return true;
}

static K_UNUSED bool k_io_resize(void *handle, k_int size, k_String *failure) {
    if (!handle)
        return k_io_message("os.resize: file is closed", failure);
    if (size < 0)
        return k_io_message("os.resize: negative size", failure);
#if defined(__EMSCRIPTEN__) || defined(__wasi__) || defined(__XCC)
    return k_io_message("os.resize: unavailable on this platform", failure);
#else
#if !defined(_WIN32)
    if ((k_int)(off_t)size != size)
        return k_io_message("os.resize: size is unsupported on this platform", failure);
#endif
    FILE *file = (FILE *)handle;
    if (fflush(file) != 0)
        return k_io_error("os.resize: flush", (k_str){0}, errno, failure);
#if defined(_WIN32)
    if (_fseeki64(file, 0, SEEK_CUR) != 0)
        return k_io_error("os.resize: seek", (k_str){0}, errno, failure);
    int code = _chsize_s(_fileno(file), size);
    if (code != 0)
        return k_io_error("os.resize", (k_str){0}, code, failure);
#else
    if (ftruncate(fileno(file), (off_t)size) != 0)
        return k_io_error("os.resize", (k_str){0}, errno, failure);
#endif
    clearerr(file);
    return true;
#endif
}

#if !defined(_WIN32) && !defined(__EMSCRIPTEN__) && !defined(__wasi__) && !defined(__XCC) && \
    defined(O_NOFOLLOW) && defined(O_NONBLOCK) && defined(O_CLOEXEC) && defined(O_NOCTTY)
#define K_IO_SECRET_MAX 4096
static bool k_io_secret_metadata(int descriptor, k_String *failure) {
    struct stat info;
    if (fstat(descriptor, &info) != 0)
        return k_io_error("os.read_secret: stat", (k_str){0}, errno, failure);
    if (!S_ISREG(info.st_mode) || info.st_uid != geteuid() || info.st_nlink != 1 ||
        (info.st_mode & (S_IRWXG | S_IRWXO)) != 0)
        return k_io_message("os.read_secret: expected a regular file with one link, owned by the current user with private permissions", failure);
    if (info.st_size > K_IO_SECRET_MAX)
        return k_io_message("os.read_secret: file exceeds 4096 bytes", failure);
    return true;
}
#endif

static K_UNUSED bool k_io_read_secret(k_str path, k_String *out, k_String *failure) {
#if defined(K_IO_SECRET_MAX)
    char *name = k_os_cpath(path);
    int descriptor = open(name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC | O_NOCTTY);
    int code = errno;
    free(name);
    if (descriptor < 0)
        return k_io_error("os.read_secret: open", (k_str){0}, code, failure);

    u8 bytes[K_IO_SECRET_MAX + 1];
    size_t length = 0;
    bool ok = k_io_secret_metadata(descriptor, failure);
    while (ok && length < sizeof bytes) {
        ssize_t count = read(descriptor, bytes + length, sizeof bytes - length);
        if (count < 0) {
            if (errno == EINTR)
                continue;
            ok = k_io_error("os.read_secret: read", (k_str){0}, errno, failure);
        } else if (count == 0) {
            break;
        } else {
            length += (size_t)count;
        }
    }
    if (ok && length > K_IO_SECRET_MAX)
        ok = k_io_message("os.read_secret: file exceeds 4096 bytes", failure);
    if (ok)
        ok = k_io_secret_metadata(descriptor, failure);
    if (close(descriptor) != 0 && ok)
        ok = k_io_error("os.read_secret: close", (k_str){0}, errno, failure);
    if (ok)
        *out = k_String_from((k_str){bytes, (k_int)length});
    volatile u8 *wipe = bytes;
    for (size_t i = 0; i < length; ++i)
        wipe[i] = 0;
    return ok;
#else
    (void)path;
    (void)out;
    return k_io_message("os.read_secret: unavailable on this platform", failure);
#endif
}

static K_UNUSED bool k_io_read(void *handle, k_int size, k_String *out, k_String *failure) {
    if (!handle)
        return k_io_message("os.read: file is closed", failure);
    if (size < 0 || (uint64_t)size > (uint64_t)SIZE_MAX)
        return k_io_message("os.read: invalid size", failure);
    k_String_clear(out);
    if (!size)
        return true;
    k_String_reserve(out, size);
    errno = 0;
    size_t count = fread(out->ptr, 1, (size_t)size, (FILE *)handle);
    if (ferror((FILE *)handle))
        return k_io_error("read", (k_str){0}, errno, failure);
    out->len = (k_int)count;
    return true;
}

// Offset reads share an open, flushed file without disturbing buffered reads.
static K_UNUSED bool k_io_read_at(void *handle, k_int offset, k_int size, k_String *out, k_String *failure) {
    if (!handle)
        return k_io_message("os.read_at: file is closed", failure);
    if (offset < 0 || size < 0 || (uint64_t)size > SIZE_MAX || offset > INT64_MAX - size)
        return k_io_message("os.read_at: invalid range", failure);
    k_String_clear(out);
    if (!size)
        return true;
#if defined(__XCC)
    return k_io_message("os.read_at: positional reads are unavailable on this platform", failure);
#elif defined(_WIN32)
    // CRT streams are synchronous. Serialize seek/read/restore on the stream.
    FILE *f = (FILE *)handle;
    _lock_file(f);
    __int64 saved = _ftelli64(f);
    bool ok = saved >= 0 && _fseeki64(f, offset, SEEK_SET) == 0;
    if (ok)
        ok = k_io_read(handle, size, out, failure);
    else
        k_io_error("read_at", (k_str){0}, errno, failure);
    if (saved >= 0 && _fseeki64(f, saved, SEEK_SET) != 0 && ok)
        ok = k_io_error("read_at", (k_str){0}, errno, failure);
    _unlock_file(f);
    return ok;
#else
    if ((k_int)(off_t)(offset + size - 1) != offset + size - 1)
        return k_io_message("os.read_at: offset too large", failure);
    int fd = fileno((FILE *)handle);
    while (out->len < size) {
        k_int chunk = size - out->len;
        if (chunk > 1048576)
            chunk = 1048576;
        k_String_reserve(out, out->len + chunk);
        ssize_t n = pread(fd, out->ptr + out->len, (size_t)chunk, (off_t)(offset + out->len));
        if (n < 0) {
            if (errno == EINTR)
                continue;
            return k_io_error("read_at", (k_str){0}, errno, failure);
        }
        if (n == 0)
            break;
        out->len += (k_int)n;
    }
    return true;
#endif
}

static K_UNUSED bool k_io_write(void *handle, k_str data, k_int *written, k_String *failure) {
    *written = 0;
    if (!handle)
        return k_io_message("os.write: file is closed", failure);
    if (data.len < 0 || (uint64_t)data.len > (uint64_t)SIZE_MAX)
        return k_io_message("os.write: invalid size", failure);
    if (!data.len)
        return true;
    errno = 0;
    size_t count = fwrite(data.ptr, 1, (size_t)data.len, (FILE *)handle);
    if (ferror((FILE *)handle))
        return k_io_error("write", (k_str){0}, errno, failure);
    *written = (k_int)count;
    return true;
}

static K_UNUSED bool k_io_seek(void *handle, k_int offset, k_int origin, k_int *position, k_String *failure) {
    if (!handle)
        return k_io_message("os.seek: file is closed", failure);
    if (origin < 0 || origin > 2)
        return k_io_message("os.seek: invalid origin", failure);
#if defined(__XCC)
    (void)offset;
    (void)position;
    return k_io_message("os.seek: seeking is unavailable on this platform", failure);
#else
    const int origins[] = {SEEK_SET, SEEK_CUR, SEEK_END};
#if defined(_WIN32)
    if (_fseeki64((FILE *)handle, offset, origins[origin]) != 0)
        return k_io_error("seek", (k_str){0}, errno, failure);
    __int64 at = _ftelli64((FILE *)handle);
#else
    if ((k_int)(off_t)offset != offset)
        return k_io_message("os.seek: offset is unsupported on this platform", failure);
    if (fseeko((FILE *)handle, (off_t)offset, origins[origin]) != 0)
        return k_io_error("seek", (k_str){0}, errno, failure);
    off_t at = ftello((FILE *)handle);
#endif
    if (at < 0)
        return k_io_error("tell", (k_str){0}, errno, failure);
    *position = (k_int)at;
    return true;
#endif
}

static K_UNUSED bool k_io_durable_supported(void) {
#if defined(__EMSCRIPTEN__) || defined(__wasi__) || defined(__XCC)
    return false;
#else
    return true;
#endif
}

static K_UNUSED bool k_io_atomic_durable_supported(void) {
#if defined(__EMSCRIPTEN__) || defined(__wasi__) || defined(__XCC)
    return false;
#else
    return true;
#endif
}

static K_UNUSED bool k_io_flush(void *handle, bool durable, k_String *failure) {
    if (!handle)
        return k_io_message("os.flush: file is closed", failure);
    if (durable && !k_io_durable_supported())
        return k_io_message("os.flush: persistent storage is not confirmed on this platform", failure);
    if (fflush((FILE *)handle) != 0)
        return k_io_error("flush", (k_str){0}, errno, failure);
    if (!durable)
        return true;
#if defined(_WIN32)
    if (_commit(_fileno((FILE *)handle)) != 0)
        return k_io_error("sync", (k_str){0}, errno, failure);
#elif !defined(__EMSCRIPTEN__) && !defined(__wasi__) && !defined(__XCC)
    if (fsync(fileno((FILE *)handle)) != 0)
        return k_io_error("sync", (k_str){0}, errno, failure);
#endif
    return true;
}

static K_UNUSED bool k_io_temporary(k_str pattern, k_String *path, void **handle, k_String *failure) {
    *handle = NULL;
    FILE *file = NULL;
#if defined(_WIN32)
    wchar_t *wide = k_io_wpath(pattern, failure);
    if (!wide)
        return false;
    size_t length = wcslen(wide);
    if (_wmktemp_s(wide, length + 1) != 0) {
        free(wide);
        return k_io_error("temporary name", pattern, errno, failure);
    }
    int descriptor = _wopen(wide, _O_CREAT | _O_EXCL | _O_RDWR | _O_BINARY | _O_NOINHERIT, _S_IREAD | _S_IWRITE);
    int code = errno;
    if (descriptor < 0) {
        free(wide);
        return k_io_error("temporary open", pattern, code, failure);
    }
    file = _fdopen(descriptor, "w+b");
    if (!file) {
        code = errno;
        _close(descriptor);
        _wremove(wide);
        free(wide);
        return k_io_error("temporary stream", pattern, code, failure);
    }
    int bytes = WideCharToMultiByte(CP_UTF8, 0, wide, (int)length, NULL, 0, NULL, NULL);
    k_String_reserve(path, bytes);
    WideCharToMultiByte(CP_UTF8, 0, wide, (int)length, (char *)path->ptr, bytes, NULL, NULL);
    path->len = bytes;
    free(wide);
#elif defined(__XCC)
    (void)pattern;
    (void)path;
    return k_io_message("os.write_atomic: exclusive temporary files are unavailable on this platform", failure);
#else
    char *name = k_os_cpath(pattern);
    int descriptor = mkstemp(name);
    int code = errno;
    if (descriptor < 0) {
        free(name);
        return k_io_error("temporary open", pattern, code, failure);
    }
#if !defined(__EMSCRIPTEN__) && !defined(__wasi__)
    if (fcntl(descriptor, F_SETFD, FD_CLOEXEC) != 0) {
        code = errno;
        close(descriptor);
        unlink(name);
        free(name);
        return k_io_error("temporary flags", pattern, code, failure);
    }
#endif
    file = fdopen(descriptor, "w+b");
    if (!file) {
        code = errno;
        close(descriptor);
        unlink(name);
        free(name);
        return k_io_error("temporary stream", pattern, code, failure);
    }
    *path = k_String_from(k_str_from_c((const u8 *)name));
    free(name);
#endif
    *handle = file;
    return true;
}

static K_UNUSED bool k_io_publish(k_str source, k_str target, bool replace_existing, k_String *failure) {
#if defined(_WIN32)
    wchar_t *from = k_io_wpath(source, failure);
    if (!from)
        return false;
    wchar_t *to = k_io_wpath(target, failure);
    if (!to) {
        free(from);
        return false;
    }
    DWORD flags = MOVEFILE_WRITE_THROUGH | (replace_existing ? MOVEFILE_REPLACE_EXISTING : 0);
    bool ok = MoveFileExW(from, to, flags) != 0;
    DWORD code = ok ? ERROR_SUCCESS : GetLastError();
    free(from);
    free(to);
    return ok || k_io_win_error(replace_existing ? "replace" : "create", code, failure);
#else
#if defined(__EMSCRIPTEN__) || defined(__wasi__) || defined(__XCC)
    if (!replace_existing)
        return k_io_message("os.write_atomic: exclusive publication is unavailable on this platform", failure);
#endif
    char *from = k_os_cpath(source), *to = k_os_cpath(target);
#if defined(__EMSCRIPTEN__) || defined(__wasi__) || defined(__XCC)
    int status = rename(from, to);
#elif defined(__ANDROID__) && defined(SYS_renameat2)
    // The Android app sandbox can deny hard links even within private storage.
    int status = replace_existing ? rename(from, to)
        : (int)syscall(SYS_renameat2, AT_FDCWD, from, AT_FDCWD, to, 1U /* RENAME_NOREPLACE */);
    if (status < 0 && !replace_existing &&
            (errno == ENOSYS || errno == EINVAL || errno == EOPNOTSUPP))
        status = link(from, to);
#else
    int status = replace_existing ? rename(from, to) : link(from, to);
#endif
    int code = errno;
    free(from);
    free(to);
    return status == 0 || k_io_error(replace_existing ? "replace" : "create", target, code, failure);
#endif
}

static K_UNUSED bool k_io_replace(k_str source, k_str target, k_String *failure) {
    return k_io_publish(source, target, true, failure);
}

static K_UNUSED bool k_io_move_exclusive(k_str source, k_str target, k_String *failure) {
#if defined(_WIN32)
    return k_io_publish(source, target, false, failure);
#elif (defined(__linux__) && defined(SYS_renameat2)) || (defined(__APPLE__) && defined(RENAME_EXCL))
    char *from = k_os_cpath(source), *to = k_os_cpath(target);
#if defined(__linux__)
    int status = (int)syscall(SYS_renameat2, AT_FDCWD, from, AT_FDCWD, to, 1U /* RENAME_NOREPLACE */);
#else
    int status = renamex_np(from, to, RENAME_EXCL);
#endif
    int code = errno;
    free(from);
    free(to);
    return status == 0 || k_io_error("rename", target, code, failure);
#else
    (void)source;
    (void)target;
    return k_io_message("os.rename_exclusive: unavailable on this platform", failure);
#endif
}

static K_UNUSED bool k_io_sync_directory(k_str path, k_String *failure) {
#if defined(_WIN32)
    /* k_io_replace uses MOVEFILE_WRITE_THROUGH: MoveFileExW returns only after the
       rename is flushed to disk, which is the Windows counterpart of a directory fsync. */
    (void)path;
    (void)failure;
    return true;
#elif defined(__EMSCRIPTEN__) || defined(__wasi__) || defined(__XCC)
    (void)path;
    return k_io_message("os.write_atomic: directory persistence is unavailable on this platform", failure);
#else
    char *name = k_os_cpath(path);
    int descriptor = open(name, O_RDONLY | O_DIRECTORY), code = errno;
    free(name);
    if (descriptor < 0)
        return k_io_error("open directory", path, code, failure);
    int status = fsync(descriptor);
    code = errno;
    int closed = close(descriptor);
    if (status != 0)
        return k_io_error("sync directory", path, code, failure);
    return closed == 0 || k_io_error("close directory", path, errno, failure);
#endif
}

static K_UNUSED bool k_io_remove(k_str path, k_String *failure) {
#if defined(_WIN32)
    wchar_t *wide = k_io_wpath(path, failure);
    if (!wide)
        return false;
    BOOL ok = DeleteFileW(wide);
    if (!ok && GetLastError() == ERROR_ACCESS_DENIED)
        ok = RemoveDirectoryW(wide);
    DWORD code = ok ? ERROR_SUCCESS : GetLastError();
    free(wide);
    return ok || k_io_win_error("remove", code, failure);
#else
    char *name = k_os_cpath(path);
    int status = remove(name), code = errno;
    free(name);
    return status == 0 || k_io_error("remove", path, code, failure);
#endif
}

#endif
