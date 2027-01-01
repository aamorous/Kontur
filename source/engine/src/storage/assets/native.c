#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif
#include "native.h"
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wchar.h>

static FILE *ka_open(const char *path) {
    wchar_t wide[32768];
    if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, wide, 32768))
        return NULL;
    return _wfopen(wide, L"rb");
}
#else
#define ka_open(path) fopen(path, "rb")
#endif
#if defined(__APPLE__)
#include <mach-o/dyld.h>
#elif defined(__linux__) && !defined(__ANDROID__)
#include <unistd.h>
#endif
static unsigned char *ka_file_read(const char *path, uint64_t limit, uint64_t *length) {
    *length = 0;
    FILE *file = ka_open(path);
    if (!file)
        return NULL;
    if (fseek(file, 0, SEEK_END) != 0) {
        fclose(file);
        return NULL;
    }
    long n = ftell(file);
    if (n < 0 || (uint64_t)n > limit || (uint64_t)n > SIZE_MAX) {
        fclose(file);
        return NULL;
    }
    if (fseek(file, 0, SEEK_SET) != 0) {
        fclose(file);
        return NULL;
    }
    unsigned char *data = malloc(n ? (size_t)n : 1);
    if (!data) {
        fclose(file);
        return NULL;
    }
    if (n && fread(data, 1, (size_t)n, file) != (size_t)n) {
        free(data);
        fclose(file);
        return NULL;
    }
    fclose(file);
    *length = (uint64_t)n;
    return data;
}
#ifdef __ANDROID__
#include <string.h>
#include <android/asset_manager.h>
#include <android/native_activity.h>
#include "../../../platform/window/window.h"

unsigned char *ka_asset_read(const char *path, uint64_t limit, uint64_t *length) {
    *length = 0;
    const ANativeActivity *activity = wnd_android_get_native_activity();
    if (!activity)
        return ka_file_read(path, limit, length);
    const char *name = strncmp(path, "assets/", 7) == 0 ? path + 7 : path;
    AAsset *asset = AAssetManager_open(activity->assetManager, name, AASSET_MODE_BUFFER);
    if (!asset)
        return ka_file_read(path, limit, length);
    off64_t n = AAsset_getLength64(asset);
    if (n < 0 || (uint64_t)n > limit || (uint64_t)n > SIZE_MAX) {
        AAsset_close(asset);
        return NULL;
    }
    unsigned char *data = malloc(n ? (size_t)n : 1);
    if (!data) {
        AAsset_close(asset);
        return NULL;
    }
    size_t at = 0;
    while (at < (size_t)n) {
        int got = AAsset_read(asset, data + at, (size_t)n - at);
        if (got <= 0) {
            free(data);
            AAsset_close(asset);
            return NULL;
        }
        at += (size_t)got;
    }
    AAsset_close(asset);
    *length = (uint64_t)n;
    return data;
}
#else
static unsigned char *ka_bundle_read(const char *path, uint64_t limit, uint64_t *length) {
    if (path[0] == '/' || path[0] == '\\' || (path[0] && path[1] == ':'))
        return NULL;
    char executable[4096];
#if defined(_WIN32)
    wchar_t wide[32768];
    DWORD n = GetModuleFileNameW(NULL, wide, 32768);
    if (n == 0 || n >= 32768 || !WideCharToMultiByte(CP_UTF8, 0, wide, -1, executable, sizeof(executable), NULL, NULL))
        return NULL;
#elif defined(__APPLE__)
    uint32_t size = sizeof(executable);
    if (_NSGetExecutablePath(executable, &size) != 0)
        return NULL;
#elif defined(__linux__)
    ssize_t n = readlink("/proc/self/exe", executable, sizeof(executable) - 1);
    if (n <= 0 || (size_t)n >= sizeof(executable) - 1)
        return NULL;
    executable[n] = 0;
#else
    (void)path;
    (void)limit;
    (void)length;
    return NULL;
#endif
    char *slash = strrchr(executable, '/');
    char *back = strrchr(executable, '\\');
    if (back && (!slash || back > slash))
        slash = back;
    if (!slash)
        return NULL;
    *slash = 0;
    char candidate[8192];
    int count = snprintf(candidate, sizeof(candidate), "%s/%s", executable, path);
    if (count < 0 || (size_t)count >= sizeof(candidate))
        return NULL;
    unsigned char *data = ka_file_read(candidate, limit, length);
    if (data)
        return data;
#if defined(__APPLE__)
    count = snprintf(candidate, sizeof(candidate), "%s/../Resources/%s", executable, path);
    if (count >= 0 && (size_t)count < sizeof(candidate))
        return ka_file_read(candidate, limit, length);
#endif
    return NULL;
}

unsigned char *ka_asset_read(const char *path, uint64_t limit, uint64_t *length) {
    unsigned char *data = ka_file_read(path, limit, length);
    return data ? data : ka_bundle_read(path, limit, length);
}
#endif
void ka_asset_free(void *data) {
    free(data);
}

/* Authoring only: atomic replace within an explicit root. Do not follow a
 * symlink/reparse point in a directory component, even inside that root. */
#if defined(__ANDROID__) || defined(__EMSCRIPTEN__)
int ka_asset_write(const char *directory, const char *name, const void *data, uint64_t length) {
    (void)directory;
    (void)name;
    (void)data;
    (void)length;
    return -1;
}
#elif defined(_WIN32)
static int ka_wide_directory(wchar_t *path) {
    for (wchar_t *at = path; *at; at++) {
        if ((*at != L'/' && *at != L'\\') || at == path || (at == path + 2 && path[1] == L':'))
            continue;
        wchar_t saved = *at;
        *at = 0;
        DWORD attributes = GetFileAttributesW(path);
        if (attributes == INVALID_FILE_ATTRIBUTES) {
            if (!CreateDirectoryW(path, NULL) && GetLastError() != ERROR_ALREADY_EXISTS) {
                *at = saved;
                return -1;
            }
            attributes = GetFileAttributesW(path);
        }
        *at = saved;
        if (attributes == INVALID_FILE_ATTRIBUTES || !(attributes & FILE_ATTRIBUTE_DIRECTORY) || (attributes & FILE_ATTRIBUTE_REPARSE_POINT))
            return -1;
    }
    return 0;
}

int ka_asset_write(const char *directory, const char *name, const void *data, uint64_t length) {
    if (!directory || !*directory || !name || !*name || (!data && length) || length > SIZE_MAX)
        return -1;
    char utf8[24576];
    int count = snprintf(utf8, sizeof utf8, "%s/%s", directory, name);
    if (count < 0 || (size_t)count >= sizeof utf8)
        return -1;
    wchar_t path[32768], pending[32768];
    if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, utf8, -1, path, 32768) || ka_wide_directory(path))
        return -1;
    static volatile LONG serial;
    HANDLE file = INVALID_HANDLE_VALUE;
    for (int attempt = 0; attempt < 100; attempt++) {
        count = swprintf(pending, 32768, L"%ls.kontur-%lu-%lu.tmp", path, (unsigned long)GetCurrentProcessId(), (unsigned long)InterlockedIncrement(&serial));
        if (count < 0 || count >= 32768)
            return -1;
        file = CreateFileW(pending, GENERIC_WRITE, 0, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
        if (file != INVALID_HANDLE_VALUE)
            break;
        if (GetLastError() != ERROR_FILE_EXISTS && GetLastError() != ERROR_ALREADY_EXISTS)
            return -1;
    }
    if (file == INVALID_HANDLE_VALUE)
        return -1;
    size_t at = 0;
    int ok = 1;
    while (at < (size_t)length) {
        DWORD chunk = (DWORD)(((size_t)length - at) > 0x40000000u ? 0x40000000u : ((size_t)length - at)), written = 0;
        if (!WriteFile(file, (const unsigned char *)data + at, chunk, &written, NULL) || !written) {
            ok = 0;
            break;
        }
        at += written;
    }
    if (ok && !FlushFileBuffers(file))
        ok = 0;
    if (!CloseHandle(file))
        ok = 0;
    if (ok && !MoveFileExW(pending, path, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH))
        ok = 0;
    if (!ok)
        DeleteFileW(pending);
    return ok ? 0 : -1;
}
#else
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

static int ka_child_directory(int parent, const char *name) {
    if (mkdirat(parent, name, 0755) && errno != EEXIST)
        return -1;
    return openat(parent, name, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
}

static int ka_root_directory(const char *path) {
    char *copy = strdup(path);
    if (!copy)
        return -1;
    int fd = open(path[0] == '/' ? "/" : ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (fd < 0) {
        free(copy);
        return -1;
    }
    char *save = NULL;
    for (char *part = strtok_r(copy, "/", &save); part; part = strtok_r(NULL, "/", &save)) {
        if (!strcmp(part, "."))
            continue;
        int next = ka_child_directory(fd, part);
        close(fd);
        fd = next;
        if (fd < 0)
            break;
    }
    free(copy);
    return fd;
}

int ka_asset_write(const char *directory, const char *name, const void *data, uint64_t length) {
    if (!directory || !*directory || !name || !*name || (!data && length) || length > SIZE_MAX)
        return -1;
    char *copy = strdup(name);
    if (!copy)
        return -1;
    int parent = ka_root_directory(directory);
    if (parent < 0) {
        free(copy);
        return -1;
    }
    char *save = NULL, *leaf = strtok_r(copy, "/", &save);
    while (leaf) {
        char *next = strtok_r(NULL, "/", &save);
        if (!next)
            break;
        int child = ka_child_directory(parent, leaf);
        close(parent);
        parent = child;
        if (parent < 0) {
            free(copy);
            return -1;
        }
        leaf = next;
    }
    if (!leaf) {
        close(parent);
        free(copy);
        return -1;
    }
    static unsigned int serial;
    char pending[96];
    int file = -1;
    for (int attempt = 0; attempt < 100; attempt++) {
        unsigned int index = __sync_add_and_fetch(&serial, 1);
        (void)snprintf(pending, sizeof pending, ".kontur-asset-%lu-%u.tmp", (unsigned long)getpid(), index);
        file = openat(parent, pending, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0644);
        if (file >= 0 || errno != EEXIST)
            break;
    }
    int ok = file >= 0;
    size_t at = 0;
    while (ok && at < (size_t)length) {
        size_t chunk = (size_t)length - at;
        if (chunk > 0x40000000u)
            chunk = 0x40000000u;
        ssize_t written = write(file, (const unsigned char *)data + at, chunk);
        if (written < 0 && errno == EINTR)
            continue;
        if (written <= 0) {
            ok = 0;
            break;
        }
        at += (size_t)written;
    }
    if (file >= 0) {
        if (ok && fsync(file))
            ok = 0;
        if (close(file))
            ok = 0;
    }
    if (ok && renameat(parent, pending, parent, leaf))
        ok = 0;
    if (!ok && file >= 0)
        (void)unlinkat(parent, pending, 0);
    close(parent);
    free(copy);
    return ok ? 0 : -1;
}
#endif
