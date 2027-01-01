#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif
#include "native.h"
#include <errno.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int ks_identifier(const char *s) {
    if (!s || !*s || strlen(s) > 128 || !strcmp(s, ".") || !strcmp(s, ".."))
        return 0;
    for (const unsigned char *p = (const unsigned char *)s; *p; ++p)
        if (!((*p >= 'a' && *p <= 'z') || (*p >= 'A' && *p <= 'Z') || (*p >= '0' && *p <= '9') || *p == '_' || *p == '-' || *p == '.'))
            return 0;
    return 1;
}

void ks_store_free(void *bytes) {
    free(bytes);
}

void *ks_store_open(const char *name, uint64_t value_limit, uint64_t total_limit, int entry_limit) {
    return ks_store_open_options(name, value_limit, total_limit, entry_limit, 0);
}

#ifdef __EMSCRIPTEN__
#include <emscripten.h>

/* JS callbacks retain JS objects only. A closed handle is invalid immediately,
 * while already accepted commits retain their database until they settle. IDs
 * are never reused, so an old callback cannot access a newly opened Store. */
EM_JS(int, ks_js_open, (const char *namespace_name, int value_limit, int total_limit, int entry_limit, int guard_web_writes), {
    let registry = Module.konturStorage;
    if (!registry) registry = Module.konturStorage = {next: 1, stores: new Map()};
    if (registry.stores.size >= 64 || registry.next > 2147483647) return 0;
    const id = registry.next++, name = UTF8ToString(namespace_name >>> 0), prefix = name + String.fromCharCode(0);
    const s = {id, values: new Map(), ready: false, error: 0, db: null, closed: false,
        bytes: 0, pending: 0, pendingBytes: 0, valueLimit: value_limit, totalLimit: total_limit,
        entryLimit: entry_limit, guardWrites: !!guard_web_writes, chain: Promise.resolve()};
    registry.stores.set(id, s);
    s.cleanup = () => {
        if (s.closed && s.pending === 0) {
            if (s.db) { s.db.close(); s.db = null; }
            registry.stores.delete(id);
        }
    };
    const matches = (raw, expected) => {
        if (expected === undefined) return raw === undefined;
        const actual = raw instanceof ArrayBuffer ? new Uint8Array(raw) : raw;
        if (!(actual instanceof Uint8Array) || actual.length !== expected.length) return false;
        for (let i = 0; i < actual.length; ++i) {
            if (actual[i] !== expected[i]) return false;
        }
        return true;
    };
    s.commit = (key, value, expected) => {
        const size = value ? value.byteLength : 0;
        s.pending++; s.pendingBytes += size;
        s.chain = s.chain.then(() => {
            if (s.error) throw Error('previous storage commit failed');
            return new Promise((resolve, reject) => {
                const tx = s.db.transaction('values', 'readwrite'), table = tx.objectStore('values');
                tx.oncomplete = resolve;
                tx.onabort = tx.onerror = () => reject(tx.error || Error('storage commit failed'));
                const storeValue = () => {
                    if (value === null) table.delete(prefix + key); else table.put(value, prefix + key);
                };
                if (s.guardWrites) {
                    const current = table.get(prefix + key);
                    current.onsuccess = () => {
                        if (matches(current.result, expected)) {
                            storeValue();
                        } else {
                            s.error = -7;
                            tx.abort();
                        }
                    };
                } else {
                    storeValue();
                }
            });
        }).catch(() => { s.error = s.error || -6; }).then(() => {
            s.pending--; s.pendingBytes -= size; s.cleanup();
        });
    };
    try {
        const request = indexedDB.open('kontur-storage-v1', 1);
        request.onupgradeneeded = () => {
            if (!request.result.objectStoreNames.contains('values')) request.result.createObjectStore('values');
        };
        request.onerror = request.onblocked = () => { s.error = -1; };
        request.onsuccess = () => {
            if (s.closed || s.error) { request.result.close(); return; }
            s.db = request.result;
            s.db.onversionchange = () => { s.error = -6; s.db.close(); };
            try {
                const tx = s.db.transaction('values', 'readonly'), table = tx.objectStore('values');
                tx.onabort = tx.onerror = () => { s.error = s.error || -1; };
                tx.oncomplete = () => { if (!s.closed && !s.error) s.ready = true; s.cleanup(); };
                const cursor = table.openCursor(IDBKeyRange.bound(prefix, prefix + String.fromCharCode(65535)));
                cursor.onsuccess = () => {
                    if (s.closed || s.error) { tx.abort(); return; }
                    const item = cursor.result;
                    if (!item) return;
                    const key = String(item.key).slice(prefix.length);
                    if (!/^[A-Za-z0-9_.-]{1,128}$/.test(key) || key === '.' || key === '..') { item.continue(); return; }
                    const raw = item.value;
                    if (!(raw instanceof Uint8Array) && !(raw instanceof ArrayBuffer)) { s.error = -1; tx.abort(); return; }
                    const bytes = raw instanceof Uint8Array ? raw : new Uint8Array(raw);
                    if (bytes.byteLength > value_limit || s.bytes + bytes.byteLength > total_limit || s.values.size >= entry_limit) {
                        s.error = -5; tx.abort(); return;
                    }
                    s.values.set(key, bytes); s.bytes += bytes.byteLength; item.continue();
                };
            } catch (_) { s.error = -1; }
        };
    } catch (_) { s.error = -1; }
    return id;
});

EM_JS(int, ks_js_status, (int id, int flushing), {
    const s = Module.konturStorage && Module.konturStorage.stores.get(id);
    if (!s || s.closed) return -3;
    if (s.error) return s.error;
    if (!s.ready) return flushing ? -2 : 0;
    return flushing && s.pending ? 0 : 1;
});

EM_JS(int, ks_js_read, (int id, const char *raw_key, unsigned char **out, uint64_t *length), {
    const s = Module.konturStorage && Module.konturStorage.stores.get(id);
    if (!s || s.closed) return -3;
    if (s.error) return s.error;
    if (!s.ready) return -2;
    const bytes = s.values.get(UTF8ToString(raw_key >>> 0));
    if (!bytes) return 0;
    const pointer = _malloc(bytes.byteLength || 1) >>> 0;
    if (!pointer) return -4;
    HEAPU8.set(bytes, pointer); HEAPU32[out >>> 2] = pointer;
    HEAPU32[length >>> 2] = bytes.byteLength; HEAPU32[(length >>> 2) + 1] = 0;
    return 1;
});

EM_JS(int, ks_js_write, (int id, const char *raw_key, const void *data, int length, int removing), {
    const s = Module.konturStorage && Module.konturStorage.stores.get(id);
    if (!s || s.closed) return -3;
    if (s.error) return s.error;
    if (!s.ready) return -2;
    const key = UTF8ToString(raw_key >>> 0), previous = s.values.get(key), old = previous ? previous.byteLength : 0;
    if (length > s.valueLimit || s.bytes - old + length > s.totalLimit ||
        (!removing && !previous && s.values.size >= s.entryLimit) || s.pending >= s.entryLimit ||
        s.pendingBytes + length > s.totalLimit) return -5;
    if (removing && !previous && !s.guardWrites) return 0;
    try {
        const offset = data >>> 0, bytes = removing ? null : HEAPU8.slice(offset, offset + length);
        if (removing) s.values.delete(key); else s.values.set(key, bytes);
        s.bytes = s.bytes - old + length; s.commit(key, bytes, s.guardWrites ? previous : undefined); return 0;
    } catch (_) { return -4; }
});

EM_JS(void, ks_js_close, (int id), {
    const registry = Module.konturStorage, s = registry && registry.stores.get(id);
    if (s) { s.closed = true; s.values.clear(); s.cleanup(); }
});

void *ks_store_open_options(const char *name, uint64_t value_limit, uint64_t total_limit, int entry_limit, int guard_web_writes) {
    if (!ks_identifier(name) || !value_limit || value_limit > total_limit || total_limit > 1073741824 || entry_limit < 1 || entry_limit > 4096)
        return NULL;
    return (void *)(uintptr_t)ks_js_open(name, (int)value_limit, (int)total_limit, entry_limit, guard_web_writes);
}

int ks_store_ready(void *s) {
    return ks_js_status((int)(uintptr_t)s, 0);
}

int ks_store_flush(void *s) {
    return ks_js_status((int)(uintptr_t)s, 1);
}

int ks_store_read(void *s, const char *key, unsigned char **out, uint64_t *length) {
    if (!ks_identifier(key) || !out || !length)
        return -1;
    *out = NULL;
    *length = 0;
    return ks_js_read((int)(uintptr_t)s, key, out, length);
}

int ks_store_write(void *s, const char *key, const void *bytes, uint64_t length) {
    if (!ks_identifier(key) || length > 1073741824 || (!bytes && length))
        return -1;
    return ks_js_write((int)(uintptr_t)s, key, bytes, (int)length, 0);
}

int ks_store_remove(void *s, const char *key) {
    if (!ks_identifier(key))
        return -1;
    return ks_js_write((int)(uintptr_t)s, key, NULL, 0, 1);
}

void ks_store_close(void *s) {
    if (s)
        ks_js_close((int)(uintptr_t)s);
}

#else

typedef struct ks_entry {
    struct ks_entry *next;
    char key[129];
    unsigned char *bytes;
    uint64_t length;
} ks_entry;

typedef struct ks_store {
    ks_entry *entries;
    uint64_t value_limit, total_limit, total;
    int entry_limit, count, error;
#ifdef _WIN32
    wchar_t *path;
#else
    int directory;
#endif
} ks_store;

static void ks_filename(const char *name, char *out, char prefix) {
    static const char alphabet[] = "abcdefghijklmnopqrstuvwxyz234567";
    *out++ = prefix;
    *out++ = '-';
    unsigned value = 0, bits = 0;
    for (const unsigned char *p = (const unsigned char *)name; *p; ++p) {
        value = (value << 8) | *p;
        bits += 8;
        while (bits >= 5) {
            bits -= 5;
            *out++ = alphabet[(value >> bits) & 31];
        }
        value &= (1u << bits) - 1;
    }
    if (bits)
        *out++ = alphabet[(value << (5 - bits)) & 31];
    memcpy(out, ".bin", 5);
}

static int ks_decode(const char *file, char key[129]) {
    size_t n = strlen(file);
    if (n < 8 || n > 211 || file[0] != 'v' || file[1] != '-' || strcmp(file + n - 4, ".bin"))
        return 0;
    size_t count = 0;
    unsigned value = 0, bits = 0;
    for (size_t i = 2; i < n - 4; ++i) {
        unsigned char ch = (unsigned char)file[i];
        unsigned digit;
        if (ch >= 'a' && ch <= 'z')
            digit = ch - 'a';
        else if (ch >= '2' && ch <= '7')
            digit = ch - '2' + 26;
        else
            return 0;
        value = (value << 5) | digit;
        bits += 5;
        if (bits >= 8) {
            bits -= 8;
            if (count >= 128 || !(value >> bits))
                return 0;
            key[count++] = (char)(value >> bits);
            value &= (1u << bits) - 1;
        }
    }
    if (value || n - 6 != (count * 8 + 4) / 5)
        return 0;
    key[count] = 0;
    return ks_identifier(key);
}

static ks_entry *ks_find(ks_store *s, const char *key) {
    for (ks_entry *e = s->entries; e; e = e->next)
        if (!strcmp(e->key, key))
            return e;
    return NULL;
}

static int ks_cache(ks_store *s, const char *key, unsigned char *bytes, uint64_t length) {
    ks_entry *e = ks_find(s, key);
    if (length > s->value_limit || length > s->total_limit - s->total + (e ? e->length : 0) || (!e && s->count >= s->entry_limit))
        return -5;
    if (!e) {
        e = calloc(1, sizeof(*e));
        if (!e)
            return -4;
        strcpy(e->key, key);
        e->next = s->entries;
        s->entries = e;
        ++s->count;
    }
    s->total -= e->length;
    free(e->bytes);
    e->bytes = bytes;
    e->length = length;
    s->total += length;
    return 0;
}

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wchar.h>

static int ks_environment(const wchar_t *name, char *out, size_t capacity) {
    wchar_t value[4096];
    DWORD n = GetEnvironmentVariableW(name, value, 4096);
    return n && n < 4096 && WideCharToMultiByte(CP_UTF8, 0, value, -1, out, (int)capacity, NULL, NULL) > 0;
}

static int ks_root(const char *name, ks_store *s) {
    char base[4096], full[8192], encoded[264];
    if (!ks_environment(L"KONTUR_STORAGE_DIR", base, sizeof(base))) {
        if (!ks_environment(L"LOCALAPPDATA", base, sizeof(base)))
            return -1;
        size_t n = strlen(base);
        if (n + 8 >= sizeof(base))
            return -1;
        strcat(base, "/Kontur");
    }
    ks_filename(name, encoded, 's');
    int n = snprintf(full, sizeof(full), "%s/%s", base, encoded);
    if (n < 0 || (size_t)n >= sizeof(full))
        return -1;
    wchar_t path[8192];
    if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, full, -1, path, 8192))
        return -1;
    for (wchar_t *p = path;; ++p) {
        if (*p && *p != L'/' && *p != L'\\')
            continue;
        if (p > path && !(p == path + 2 && path[1] == L':')) {
            wchar_t saved = *p;
            *p = 0;
            DWORD attr = GetFileAttributesW(path);
            if (attr == INVALID_FILE_ATTRIBUTES) {
                if (!CreateDirectoryW(path, NULL) && GetLastError() != ERROR_ALREADY_EXISTS) {
                    *p = saved;
                    return -1;
                }
                attr = GetFileAttributesW(path);
            }
            *p = saved;
            if (attr == INVALID_FILE_ATTRIBUTES || !(attr & FILE_ATTRIBUTE_DIRECTORY) || (attr & FILE_ATTRIBUTE_REPARSE_POINT))
                return -1;
        }
        if (!*p)
            break;
    }
    s->path = _wcsdup(path);
    return s->path ? 0 : -4;
}

static int ks_path(ks_store *s, const char *file, wchar_t path[8192]) {
    wchar_t leaf[512];
    return MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, file, -1, leaf, 512) && swprintf(path, 8192, L"%ls/%ls", s->path, leaf) > 0;
}

static int ks_load(ks_store *s) {
    wchar_t pattern[8192];
    if (swprintf(pattern, 8192, L"%ls/v-*.bin", s->path) <= 0)
        return -1;
    WIN32_FIND_DATAW info;
    HANDLE search = FindFirstFileW(pattern, &info);
    if (search == INVALID_HANDLE_VALUE)
        return GetLastError() == ERROR_FILE_NOT_FOUND ? 0 : -1;
    int code = 0;
    do {
        char file[512], key[129];
        if (!WideCharToMultiByte(CP_UTF8, 0, info.cFileName, -1, file, sizeof(file), NULL, NULL) || !ks_decode(file, key))
            continue;
        if (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) {
            code = -1;
            break;
        }
        uint64_t length = ((uint64_t)info.nFileSizeHigh << 32) | info.nFileSizeLow;
        if (length > s->value_limit || length > SIZE_MAX || length > s->total_limit - s->total || s->count >= s->entry_limit) {
            code = -5;
            break;
        }
        wchar_t path[8192];
        if (!ks_path(s, file, path)) {
            code = -1;
            break;
        }
        FILE *f = _wfopen(path, L"rb");
        unsigned char *bytes = malloc(length ? (size_t)length : 1);
        if (!f || !bytes) {
            if (f)
                fclose(f);
            free(bytes);
            code = -1;
            break;
        }
        int ok = fread(bytes, 1, (size_t)length, f) == (size_t)length;
        fclose(f);
        code = ok ? ks_cache(s, key, bytes, length) : -1;
        if (code) {
            free(bytes);
            break;
        }
    } while (FindNextFileW(search, &info));
    if (!code && GetLastError() != ERROR_NO_MORE_FILES)
        code = -1;
    FindClose(search);
    return code;
}

static int ks_commit(ks_store *s, const char *key, const void *bytes, uint64_t length, int removing) {
    char file[264];
    ks_filename(key, file, 'v');
    wchar_t path[8192];
    if (!ks_path(s, file, path))
        return -1;
    if (removing)
        return DeleteFileW(path) || GetLastError() == ERROR_FILE_NOT_FOUND ? 0 : -1;
    wchar_t pending[8192];
    static volatile LONG serial;
    HANDLE out = INVALID_HANDLE_VALUE;
    for (int attempt = 0; attempt < 100; ++attempt) {
        if (swprintf(pending, 8192, L"%ls.%lu.%lu.tmp", path, (unsigned long)GetCurrentProcessId(), (unsigned long)InterlockedIncrement(&serial)) <= 0)
            return -1;
        out = CreateFileW(pending, GENERIC_WRITE, 0, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
        if (out != INVALID_HANDLE_VALUE || (GetLastError() != ERROR_FILE_EXISTS && GetLastError() != ERROR_ALREADY_EXISTS))
            break;
    }
    if (out == INVALID_HANDLE_VALUE)
        return -1;
    uint64_t at = 0;
    int ok = 1;
    while (at < length) {
        DWORD written = 0, n = (DWORD)((length - at) > 0x40000000 ? 0x40000000 : length - at);
        if (!WriteFile(out, (const unsigned char *)bytes + (size_t)at, n, &written, NULL) || !written) {
            ok = 0;
            break;
        }
        at += written;
    }
    if (ok && !FlushFileBuffers(out))
        ok = 0;
    if (!CloseHandle(out))
        ok = 0;
    if (ok && !MoveFileExW(pending, path, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH))
        ok = 0;
    if (!ok)
        DeleteFileW(pending);
    return ok ? 0 : -1;
}
#else
#include <dirent.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#ifdef __ANDROID__
#include <android/native_activity.h>
#include "../../platform/window/window.h"
#endif

static int ks_root(const char *name, ks_store *s) {
    char base[4096], encoded[264];
    const char *override = getenv("KONTUR_STORAGE_DIR");
    int n;
    if (override && *override)
        n = snprintf(base, sizeof(base), "%s", override);
    else {
#ifdef __ANDROID__
        const ANativeActivity *activity = wnd_android_get_native_activity();
        if (!activity || !activity->internalDataPath)
            return -1;
        n = snprintf(base, sizeof(base), "%s/kontur", activity->internalDataPath);
#else
#ifdef __APPLE__
        const char *home = getenv("HOME");
        if (!home || home[0] != '/')
            return -1;
        n = snprintf(base, sizeof(base), "%s/Library/Application Support/Kontur", home);
#else
        const char *xdg = getenv("XDG_DATA_HOME");
        if (xdg && xdg[0] == '/')
            n = snprintf(base, sizeof(base), "%s/kontur", xdg);
        else {
            const char *home = getenv("HOME");
            if (!home || home[0] != '/')
                return -1;
            n = snprintf(base, sizeof(base), "%s/.local/share/kontur", home);
        }
#endif
#endif
    }
    if (n <= 0 || (size_t)n >= sizeof(base) || base[0] != '/')
        return -1;
    for (char *p = base + 1;; ++p) {
        if (*p && *p != '/')
            continue;
        char saved = *p;
        *p = 0;
        if (mkdir(base, 0700) && errno != EEXIST) {
            *p = saved;
            return -1;
        }
        *p = saved;
        if (!*p)
            break;
    }
    int parent = open(base, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (parent < 0)
        return -1;
    ks_filename(name, encoded, 's');
    if (mkdirat(parent, encoded, 0700) && errno != EEXIST) {
        close(parent);
        return -1;
    }
    s->directory = openat(parent, encoded, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
    close(parent);
    return s->directory < 0 ? -1 : 0;
}

static int ks_load(ks_store *s) {
    int copy = dup(s->directory);
    if (copy < 0)
        return -1;
    DIR *dir = fdopendir(copy);
    if (!dir) {
        close(copy);
        return -1;
    }
    int code = 0;
    struct dirent *item;
    errno = 0;
    while ((item = readdir(dir))) {
        char key[129];
        if (!ks_decode(item->d_name, key))
            continue;
        int file = openat(s->directory, item->d_name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
        struct stat info;
        if (file < 0 || fstat(file, &info) || !S_ISREG(info.st_mode) || info.st_size < 0) {
            if (file >= 0)
                close(file);
            code = -1;
            break;
        }
        uint64_t length = (uint64_t)info.st_size;
        if (length > s->value_limit || length > SIZE_MAX || length > s->total_limit - s->total || s->count >= s->entry_limit) {
            close(file);
            code = -5;
            break;
        }
        unsigned char *bytes = malloc(length ? (size_t)length : 1);
        if (!bytes) {
            close(file);
            code = -4;
            break;
        }
        uint64_t at = 0;
        while (at < length) {
            ssize_t got = read(file, bytes + (size_t)at, (size_t)(length - at));
            if (got < 0 && errno == EINTR)
                continue;
            if (got <= 0) {
                code = -1;
                break;
            }
            at += (uint64_t)got;
        }
        close(file);
        if (!code)
            code = ks_cache(s, key, bytes, length);
        if (code) {
            free(bytes);
            break;
        }
        errno = 0;
    }
    if (!code && errno)
        code = -1;
    closedir(dir);
    return code;
}

static int ks_commit(ks_store *s, const char *key, const void *bytes, uint64_t length, int removing) {
    char file[264];
    ks_filename(key, file, 'v');
    if (removing) {
        if (unlinkat(s->directory, file, 0) && errno != ENOENT)
            return -1;
        return fsync(s->directory) ? -2 : 0;
    }
    static unsigned int serial;
    char pending[96];
    int fd = -1;
    for (int attempt = 0; attempt < 100; ++attempt) {
        unsigned index = __sync_add_and_fetch(&serial, 1);
        (void)snprintf(pending, sizeof(pending), ".pending-%lu-%u", (unsigned long)getpid(), index);
        fd = openat(s->directory, pending, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0600);
        if (fd >= 0 || errno != EEXIST)
            break;
    }
    if (fd < 0)
        return -1;
    uint64_t at = 0;
    int ok = 1;
    while (at < length) {
        ssize_t wrote = write(fd, (const unsigned char *)bytes + (size_t)at, (size_t)(length - at));
        if (wrote < 0 && errno == EINTR)
            continue;
        if (wrote <= 0) {
            ok = 0;
            break;
        }
        at += (uint64_t)wrote;
    }
    if (ok && fsync(fd))
        ok = 0;
    if (close(fd))
        ok = 0;
    if (ok && renameat(s->directory, pending, s->directory, file))
        ok = 0;
    if (!ok) {
        (void)unlinkat(s->directory, pending, 0);
        return -1;
    }
    return fsync(s->directory) ? -2 : 0;
}
#endif

void ks_store_close(void *handle) {
    ks_store *s = handle;
    if (!s)
        return;
    while (s->entries) {
        ks_entry *next = s->entries->next;
        free(s->entries->bytes);
        free(s->entries);
        s->entries = next;
    }
#ifdef _WIN32
    free(s->path);
#else
    if (s->directory >= 0)
        close(s->directory);
#endif
    free(s);
}

void *ks_store_open_options(const char *name, uint64_t value_limit, uint64_t total_limit, int entry_limit, int guard_web_writes) {
    (void)guard_web_writes;
    if (!ks_identifier(name) || !value_limit || value_limit > total_limit || total_limit > 1073741824 || entry_limit < 1 || entry_limit > 4096)
        return NULL;
    ks_store *s = calloc(1, sizeof(*s));
    if (!s)
        return NULL;
    s->value_limit = value_limit;
    s->total_limit = total_limit;
    s->entry_limit = entry_limit;
#ifndef _WIN32
    s->directory = -1;
#endif
    if (ks_root(name, s) || ks_load(s)) {
        ks_store_close(s);
        return NULL;
    }
    return s;
}

int ks_store_ready(void *handle) {
    ks_store *s = handle;
    return !s ? -3 : s->error ? s->error
                              : 1;
}

int ks_store_flush(void *handle) {
    return ks_store_ready(handle);
}

int ks_store_read(void *handle, const char *key, unsigned char **out, uint64_t *length) {
    if (!ks_identifier(key) || !out || !length)
        return -1;
    *out = NULL;
    *length = 0;
    int ready = ks_store_ready(handle);
    if (ready < 0)
        return ready;
    ks_entry *e = ks_find(handle, key);
    if (!e)
        return 0;
    unsigned char *bytes = malloc(e->length ? (size_t)e->length : 1);
    if (!bytes)
        return -4;
    if (e->length)
        memcpy(bytes, e->bytes, (size_t)e->length);
    *out = bytes;
    *length = e->length;
    return 1;
}

int ks_store_write(void *handle, const char *key, const void *bytes, uint64_t length) {
    if (!ks_identifier(key) || (!bytes && length))
        return -1;
    int ready = ks_store_ready(handle);
    if (ready < 0)
        return ready;
    ks_store *s = handle;
    ks_entry *old = ks_find(s, key);
    if (length > s->value_limit || length > s->total_limit - s->total + (old ? old->length : 0) || (!old && s->count >= s->entry_limit))
        return -5;
    unsigned char *copy = malloc(length ? (size_t)length : 1);
    if (!copy)
        return -4;
    if (length)
        memcpy(copy, bytes, (size_t)length);
    // Reserve cache metadata before committing: allocation failure cannot leave
    // disk changed while this handle reports an old value.
    ks_entry *created = NULL;
    if (!old) {
        created = calloc(1, sizeof(*created));
        if (!created) {
            free(copy);
            return -4;
        }
    }
    int result = ks_commit(s, key, bytes, length, 0);
    if (result == -1) {
        free(copy);
        free(created);
        return -6;
    }
    if (created) {
        strcpy(created->key, key);
        created->next = s->entries;
        s->entries = created;
        ++s->count;
        old = created;
    }
    s->total -= old->length;
    free(old->bytes);
    old->bytes = copy;
    old->length = length;
    s->total += length;
    if (result == -2) {
        s->error = -6;
        return -6;
    }
    return 0;
}

int ks_store_remove(void *handle, const char *key) {
    if (!ks_identifier(key))
        return -1;
    int ready = ks_store_ready(handle);
    if (ready < 0)
        return ready;
    ks_store *s = handle;
    ks_entry **at = &s->entries;
    while (*at && strcmp((*at)->key, key))
        at = &(*at)->next;
    if (!*at)
        return 0;
    int result = ks_commit(s, key, NULL, 0, 1);
    if (result == -1)
        return -6;
    ks_entry *e = *at;
    *at = e->next;
    s->total -= e->length;
    --s->count;
    free(e->bytes);
    free(e);
    if (result == -2) {
        s->error = -6;
        return -6;
    }
    return 0;
}
#endif
