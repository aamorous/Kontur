#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#ifndef _DARWIN_C_SOURCE
#define _DARWIN_C_SOURCE
#endif
#include "native.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <sys/stat.h>
#ifdef _WIN32
#include <windows.h>
#include <wchar.h>
#include <shellapi.h>
#include <direct.h>
#include <io.h>
#else
#include <dirent.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/file.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#else
#include <sched.h>
#endif
#ifdef __GLIBC__
#include <gnu/libc-version.h>
#endif
#endif

static char kb_message[1024], kb_path[32768];

void kb_init(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
#ifdef _WIN32
    SetConsoleCP(CP_UTF8);
    SetConsoleOutputCP(CP_UTF8);
#endif
}

void kb_warn(const char *text) {
    fprintf(stderr, "%s\n", text);
}

const char *kb_libc(void) {
#ifdef __GLIBC__
    return gnu_get_libc_version();
#else
    return "";
#endif
}

static int fail(const char *what) {
#ifdef _WIN32
    snprintf(kb_message, sizeof kb_message, "%s: errno=%d, Win32=%lu", what, errno, (unsigned long)GetLastError());
#else
    snprintf(kb_message, sizeof kb_message, "%s: %s", what, strerror(errno));
#endif
    return -1;
}

const char *kb_error(void) {
    return kb_message;
}

const char *kb_float9(float value) {
    snprintf(kb_path, sizeof kb_path, "%.9g", (double)value);
    return kb_path;
}
#ifdef _WIN32
static wchar_t *wide(const char *text) {
    int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text, -1, NULL, 0);
    if (!n)
        return NULL;
    wchar_t *out = calloc((size_t)n, sizeof *out);
    if (out)
        MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text, -1, out, n);
    return out;
}

static const char *utf8_raw(const wchar_t *text) {
    if (!WideCharToMultiByte(CP_UTF8, 0, text, -1, kb_path, sizeof kb_path, NULL, NULL)) {
        fail("UTF-8 path");
        return "";
    }
    return kb_path;
}

static const char *utf8(const wchar_t *text) {
    utf8_raw(text);
    for (char *p = kb_path; *p; ++p)
        if (*p == '\\')
            *p = '/';
    return kb_path;
}

static FILE *open_file(const char *path, const wchar_t *mode) {
    wchar_t *p = wide(path);
    FILE *f = p ? _wfopen(p, mode) : NULL;
    free(p);
    return f;
}

static wchar_t **win_args;
static int win_arg_count;
#endif

const char *kb_host_os(void) {
#if defined(_WIN32)
    return "windows";
#elif defined(__APPLE__)
    return "macos";
#elif defined(__ANDROID__)
    return "android";
#else
    return "linux";
#endif
}

const char *kb_host_arch(void) {
#if defined(__aarch64__) || defined(_M_ARM64)
    return "arm64";
#else
    return "x64";
#endif
}

int kb_arg_count(void) {
#ifdef _WIN32
#if defined(KONTUR_BUILDER_AMALGAMATION) && defined(KONTUR_SELF_HOSTED)
    if (nk_build_arguments.n) return nk_build_arguments.n - 1;
#endif
    if (!win_args)
        win_args = CommandLineToArgvW(GetCommandLineW(), &win_arg_count);
    return win_arg_count;
#else
    return 0;
#endif
}

const char *kb_arg(int index) {
#ifdef _WIN32
#if defined(KONTUR_BUILDER_AMALGAMATION) && defined(KONTUR_SELF_HOSTED)
    if (nk_build_arguments.n)
        return index >= 0 && index < kb_arg_count() ? nk_build_arguments.d[index] : "";
#endif
    return index >= 0 && index < kb_arg_count() ? utf8_raw(win_args[index]) : "";
#else
    (void)index;
    return "";
#endif
}

const char *kb_getenv(const char *key) {
#ifdef _WIN32
    wchar_t *k = wide(key);
    const wchar_t *value = k ? _wgetenv(k) : NULL;
    free(k);
    return value ? utf8_raw(value) : NULL;
#else
    return getenv(key);
#endif
}

static char **list_names;
static int list_size;

int kb_list_count(const char *path) {
    for (int i = 0; i < list_size; i++) {
        free(list_names[i]);
    }
    free(list_names);
    list_names = NULL;
    list_size = 0;
#ifdef _WIN32
    wchar_t *p = wide(path);
    if (!p)
        return fail("list path");
    size_t length = wcslen(p);
    wchar_t *pattern = calloc(length + 3, sizeof *pattern);
    if (!pattern) {
        free(p);
        return fail("list allocation");
    }
    wcscpy(pattern, p);
    wcscat(pattern, L"/*");
    free(p);
    WIN32_FIND_DATAW entry;
    HANDLE h = FindFirstFileW(pattern, &entry);
    free(pattern);
    if (h == INVALID_HANDLE_VALUE)
        return GetLastError() == ERROR_FILE_NOT_FOUND && kb_kind(path) == 2 ? 0 : fail("list directory");
    do {
        const char *name = utf8(entry.cFileName);
#else
    DIR *directory = opendir(path);
    if (!directory)
        return fail("list directory");
    struct dirent *entry;
    while ((entry = readdir(directory))) {
        const char *name = entry->d_name;
#endif
        if (!strcmp(name, ".") || !strcmp(name, ".."))
            continue;
        char **grown = realloc(list_names, (size_t)(list_size + 1) * sizeof *grown);
        if (!grown) {
#ifdef _WIN32
            FindClose(h);
#else
            closedir(directory);
#endif
            return fail("list allocation");
        }
        list_names = grown;
        list_names[list_size] = strdup(name);
        if (!list_names[list_size])
            return fail("list allocation");
        list_size++;
#ifdef _WIN32
    } while (FindNextFileW(h, &entry));
    FindClose(h);
#else
    }
    closedir(directory);
#endif
    return list_size;
}

const char *kb_list_name(int index) {
    return index >= 0 && index < list_size ? list_names[index] : "";
}

const char *kb_cwd(void) {
#ifdef _WIN32
    wchar_t p[32768];
    if (!_wgetcwd(p, 32768)) {
        fail("cwd");
        return "";
    }
    return utf8(p);
#else
    if (!getcwd(kb_path, sizeof kb_path)) {
        fail("cwd");
        return "";
    }
    return kb_path;
#endif
}

const char *kb_shader_archive(const char *folder) {
#ifdef KB_HAS_SHADER_ARCHIVE
    if (folder && *folder) {
        size_t length = strlen(folder) + sizeof KB_SHADER_NAME + 1;
        char *path = malloc(length);
        if (!path) return NULL;
        snprintf(path, length, "%s/%s", folder, KB_SHADER_NAME);
        int status = kb_write(path, kb_shader_bytes, sizeof kb_shader_bytes);
        free(path);
        if (status != 0) return NULL;
    }
    return KB_SHADER_NAME;
#else
    (void)folder;
    return "";
#endif
}

const char *kb_game_settings(const char *path) {
#if defined(KONTUR_BUILDER_AMALGAMATION) && defined(KONTUR_SELF_HOSTED)
    return game_settings_source(path, false);
#else
    (void)path;
    return "";
#endif
}

const char *kb_engine_sources(void) {
#ifdef KONTUR_BUILDER_AMALGAMATION
    const char *archive = strstr(self_text(), "\n//@file engine/");
    if (archive) return archive + 1;
#endif
    return "";
}

const char *kb_executable(void) {
#ifdef _WIN32
    wchar_t p[32768];
    DWORD n = GetModuleFileNameW(NULL, p, 32768);
    if (!n || n >= 32768)
        return "";
    return utf8(p);
#elif defined(__APPLE__)
    char p[32768];
    uint32_t n = sizeof p;
    if (_NSGetExecutablePath(p, &n))
        return "";
    return kb_real(p);
#else
    ssize_t n = readlink("/proc/self/exe", kb_path, sizeof kb_path - 1);
    if (n < 0)
        return "";
    kb_path[n] = 0;
    return kb_path;
#endif
}

const char *kb_real(const char *path) {
#ifdef _WIN32
    wchar_t *p = wide(path), out[32768];
    DWORD n = p ? GetFullPathNameW(p, 32768, out, NULL) : 0;
    free(p);
    if (!n || n >= 32768)
        return "";
    HANDLE h = CreateFileW(out, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    if (h != INVALID_HANDLE_VALUE) {
        wchar_t final[32768];
        DWORD m = GetFinalPathNameByHandleW(h, final, 32768, FILE_NAME_NORMALIZED);
        CloseHandle(h);
        if (m && m < 32768)
            return utf8(wcsncmp(final, L"\\\\?\\", 4) == 0 ? final + 4 : final);
    }
    return utf8(out);
#else
    if (!realpath(path, kb_path)) {
        fail("realpath");
        return "";
    }
    return kb_path;
#endif
}

int kb_kind(const char *path) {
#ifdef _WIN32
    wchar_t *p = wide(path);
    DWORD a = p ? GetFileAttributesW(p) : INVALID_FILE_ATTRIBUTES;
    free(p);
    return a == INVALID_FILE_ATTRIBUTES ? 0 : (a & FILE_ATTRIBUTE_DIRECTORY) ? 2
                                                                             : 1;
#else
    struct stat s;
    if (stat(path, &s))
        return 0;
    return S_ISDIR(s.st_mode) ? 2 : 1;
#endif
}

int64_t kb_stamp(const char *path) {
#ifdef _WIN32
    wchar_t *p = wide(path);
    WIN32_FILE_ATTRIBUTE_DATA s;
    BOOL ok = p && GetFileAttributesExW(p, GetFileExInfoStandard, &s);
    free(p);
    if (!ok)
        return -1;
    return (int64_t)(((uint64_t)s.ftLastWriteTime.dwHighDateTime << 32) | s.ftLastWriteTime.dwLowDateTime);
#else
    struct stat s;
    if (stat(path, &s))
        return -1;
#ifdef __APPLE__
    return (int64_t)s.st_mtimespec.tv_sec * 1000000000 + s.st_mtimespec.tv_nsec;
#else
    return (int64_t)s.st_mtim.tv_sec * 1000000000 + s.st_mtim.tv_nsec;
#endif
#endif
}

int64_t kb_size(const char *path) {
#ifdef _WIN32
    wchar_t *p = wide(path);
    WIN32_FILE_ATTRIBUTE_DATA s;
    BOOL ok = p && GetFileAttributesExW(p, GetFileExInfoStandard, &s);
    free(p);
    return ok ? (int64_t)(((uint64_t)s.nFileSizeHigh << 32) | s.nFileSizeLow) : -1;
#else
    struct stat s;
    return stat(path, &s) ? -1 : (int64_t)s.st_size;
#endif
}

int kb_write(const char *path, const void *data, int64_t size) {
#ifdef _WIN32
    FILE *f = open_file(path, L"wb");
#else
    FILE *f = fopen(path, "wb");
#endif
    if (!f) {
        return fail("write");
    }
    int bad = fwrite(data, 1, (size_t)size, f) != (size_t)size;
    if (fclose(f))
        bad = 1;
    return bad ? fail("write") : 0;
}

int64_t kb_lock(const char *path) {
#ifdef _WIN32
  wchar_t *p = wide(path);
  HANDLE h = p ? CreateFileW(p, GENERIC_READ | GENERIC_WRITE,
                             FILE_SHARE_READ | FILE_SHARE_WRITE, NULL,
                             OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL)
               : INVALID_HANDLE_VALUE;
  free(p);
  if (h == INVALID_HANDLE_VALUE) {
    fail("cache lock");
    return -1;
  }
  OVERLAPPED at = {0};
  if (!LockFileEx(h, LOCKFILE_EXCLUSIVE_LOCK, 0, 1, 0, &at)) {
    fail("cache lock");
    CloseHandle(h);
    return -1;
  }
  return (int64_t)(intptr_t)h;
#else
  int fd = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0600);
  if (fd < 0) {
    fail("cache lock");
    return -1;
  }
  int status;
  do {
    status = flock(fd, LOCK_EX);
  } while (status < 0 && errno == EINTR);
  if (status < 0) {
    fail("cache lock");
    close(fd);
    return -1;
  }
  return fd;
#endif
}

void kb_unlock(int64_t handle) {
#ifdef _WIN32
  CloseHandle((HANDLE)(intptr_t)handle);
#else
  close((int)handle);
#endif
}

int kb_chdir(const char *path) {
#ifdef _WIN32
    wchar_t *p = wide(path);
    int r = p ? _wchdir(p) : -1;
    free(p);
#else
    int r = chdir(path);
#endif
    return r ? fail("chdir") : 0;
}

int kb_env(const char *key, const char *value) {
#ifdef _WIN32
    wchar_t *k = wide(key), *v = wide(value);
    int r = k && v ? _wputenv_s(k, v) : -1;
    free(k);
    free(v);
#else
    int r = setenv(key, value, 1);
#endif
    return r ? fail("set environment") : 0;
}

/* The archive writer stages in a new sibling, never in an existing tree. */
int kb_private_directory(const char *path) {
#ifdef _WIN32
    wchar_t *p = wide(path);
    int r = p ? _wmkdir(p) : -1;
    free(p);
#else
    int r = mkdir(path, 0700);
#endif
    return r ? fail("create private directory") : 0;
}

int kb_plain_file(const char *path) {
#ifdef _WIN32
    wchar_t *p = wide(path);
    DWORD a = p ? GetFileAttributesW(p) : INVALID_FILE_ATTRIBUTES;
    free(p);
    return a != INVALID_FILE_ATTRIBUTES && !(a & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT | FILE_ATTRIBUTE_DEVICE));
#else
    struct stat s;
    return lstat(path, &s) == 0 && S_ISREG(s.st_mode);
#endif
}

int kb_mkdir(const char *path) {
#ifdef _WIN32
    wchar_t *p = wide(path);
    int r = p ? _wmkdir(p) : -1;
    free(p);
#else
    int r = mkdir(path, 0755);
#endif
    return r && !(errno == EEXIST && kb_kind(path) == 2) ? fail("mkdir") : 0;
}

int kb_unlink(const char *path) {
#ifdef _WIN32
    wchar_t *p = wide(path);
    int r = p ? _wremove(p) : -1;
    if (r && p)
        r = _wrmdir(p);
    free(p);
#else
    int r = remove(path);
#endif
    return r && errno != ENOENT ? fail("remove") : 0;
}

int kb_link(const char *from, const char *to) {
#ifdef _WIN32
    (void)from;
    (void)to;
    return fail("symlink is only used by Linux TinyCC");
#else
    return symlink(from, to) ? fail("symlink") : 0;
#endif
}

int kb_is_link(const char *path) {
#ifdef _WIN32
    wchar_t *p = wide(path);
    DWORD a = p ? GetFileAttributesW(p) : INVALID_FILE_ATTRIBUTES;
    free(p);
    return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_REPARSE_POINT) != 0;
#else
    struct stat s;
    return lstat(path, &s) == 0 && S_ISLNK(s.st_mode);
#endif
}

int kb_chmod(const char *path) {
#ifdef _WIN32
    (void)path;
    return 0;
#else
    return chmod(path, 0755) ? fail("chmod") : 0;
#endif
}

int kb_pid(void) {
#ifdef _WIN32
    return (int)GetCurrentProcessId();
#else
    return (int)getpid();
#endif
}

const char *kb_find(const char *name) {
#ifdef _WIN32
    wchar_t *p = wide(name), out[32768];
    DWORD n = p ? SearchPathW(NULL, p, L".exe", 32768, out, NULL) : 0;
    free(p);
    return n && n < 32768 ? utf8(out) : "";
#else
    if (strchr(name, '/'))
        return access(name, X_OK) == 0 ? kb_real(name) : "";
    const char *env = getenv("PATH");
    char *paths = strdup(env ? env : ""), *at = paths;
    while (at) {
        char *next = strchr(at, ':');
        if (next)
            *next++ = 0;
        snprintf(kb_path, sizeof kb_path, "%s/%s", *at ? at : ".", name);
        if (access(kb_path, X_OK) == 0) {
            free(paths);
            return kb_path;
        }
        at = next;
    }
    free(paths);
    return "";
#endif
}

int kb_jobs(void) {
#ifdef _WIN32
    SYSTEM_INFO s;
    GetSystemInfo(&s);
    return (int)s.dwNumberOfProcessors;
#else
    long n = sysconf(_SC_NPROCESSORS_ONLN);
#ifdef __linux__
    cpu_set_t cpus;
    if (sched_getaffinity(0, sizeof cpus, &cpus) == 0)
        n = CPU_COUNT(&cpus);
    FILE *f = fopen("/sys/fs/cgroup/cpu.max", "r");
    if (f) {
        char q[64];
        long long p = 0;
        if (fscanf(f, "%63s %lld", q, &p) == 2 && strcmp(q, "max") && p > 0) {
            long long quota = strtoll(q, NULL, 10), limit = (quota + p - 1) / p;
            if (limit > 0 && limit < n)
                n = (long)limit;
        }
        fclose(f);
    }
#endif
    return n > 0 ? (int)n : 1;
#endif
}

/* Scoped toolchain environments preserve absent and present-but-empty keys. */
int kb_env_exists(const char *key) {
#ifdef _WIN32
    wchar_t *name = wide(key);
    if (!name)
        return 0;
    SetLastError(ERROR_SUCCESS);
    DWORD n = GetEnvironmentVariableW(name, NULL, 0);
    DWORD error = GetLastError();
    free(name);
    return n != 0 || error != ERROR_ENVVAR_NOT_FOUND;
#else
    return getenv(key) != NULL;
#endif
}

int kb_env_restore(const char *key, const char *value, int existed) {
#ifdef _WIN32
    wchar_t *name = wide(key), *text = wide(value);
    if (!name || !text) {
        free(name);
        free(text);
        return fail("environment");
    }
    int bad = _wputenv_s(name, existed ? text : L"");
    if (!SetEnvironmentVariableW(name, existed ? text : NULL))
        bad = 1;
    free(name);
    free(text);
    return bad ? fail("environment") : 0;
#else
    return (existed ? setenv(key, value, 1) : unsetenv(key)) ? fail("environment") : 0;
#endif
}

int64_t kb_emit_delta(const char *path, int64_t offset) {
#ifdef _WIN32
    FILE *file = open_file(path, L"rb");
#else
    FILE *file = fopen(path, "rb");
#endif
    if (!file)
        return offset;
    if (offset < 0)
        offset = 0;
#ifdef _WIN32
    if (_fseeki64(file, offset, SEEK_SET)) {
        fclose(file);
        return offset;
    }
#else
    if (fseeko(file, (off_t)offset, SEEK_SET)) {
        fclose(file);
        return offset;
    }
#endif
    char bytes[4096];
    size_t left = 65536, total = 0;
    while (left) {
        size_t wanted = left < sizeof bytes ? left : sizeof bytes;
        size_t n = fread(bytes, 1, wanted, file);
        if (!n)
            break;
        fwrite(bytes, 1, n, stdout);
        left -= n;
        total += n;
        if (n < wanted)
            break;
    }
    fclose(file);
    if (total)
        fflush(stdout);
    return offset + (int64_t)total;
}

int kb_add_user_path(const char *directory) {
#ifdef _WIN32
    wchar_t *bin = wide(directory), *old = NULL, *updated = NULL;
    HKEY key = NULL;
    LSTATUS status = ERROR_INVALID_PARAMETER;
    int changed = 0;
    if (!bin || !*bin)
        goto done;
    for (wchar_t *p = bin; *p; ++p)
        if (*p == L'/') *p = L'\\';
    status = RegCreateKeyExW(HKEY_CURRENT_USER, L"Environment", 0, NULL, 0,
                             KEY_QUERY_VALUE | KEY_SET_VALUE, NULL, &key, NULL);
    if (status != ERROR_SUCCESS)
        goto done;
    DWORD type = REG_EXPAND_SZ, bytes = 0;
    status = RegQueryValueExW(key, L"Path", NULL, &type, NULL, &bytes);
    if (status == ERROR_FILE_NOT_FOUND) {
        type = REG_EXPAND_SZ;
        bytes = 0;
    } else if (status != ERROR_SUCCESS) {
        goto done;
    } else if (type != REG_SZ && type != REG_EXPAND_SZ) {
        status = ERROR_INVALID_DATATYPE;
        goto done;
    }
    old = calloc(bytes / sizeof(wchar_t) + 1, sizeof(wchar_t));
    size_t length = wcslen(bin);
    updated = calloc(length + bytes / sizeof(wchar_t) + 2, sizeof(wchar_t));
    if (!old || !updated) {
        status = ERROR_OUTOFMEMORY;
        goto done;
    }
    if (bytes) {
        status = RegQueryValueExW(key, L"Path", NULL, NULL, (BYTE *)old, &bytes);
        if (status != ERROR_SUCCESS)
            goto done;
    }
    /* Keep expandable entries intact and move this compiler to the front. */
    wcscpy(updated, bin);
    wchar_t *next = updated + length;
    for (const wchar_t *p = old; *p;) {
        const wchar_t *end = wcschr(p, L';');
        size_t n = end ? (size_t)(end - p) : wcslen(p);
        if (n && !(n == length && !_wcsnicmp(p, bin, length))) {
            *next++ = L';';
            wmemcpy(next, p, n);
            next += n;
        }
        if (!end) break;
        p = end + 1;
    }
    status = ERROR_SUCCESS;
    if (_wcsicmp(old, updated)) {
        status = RegSetValueExW(key, L"Path", 0, type, (const BYTE *)updated,
                                (DWORD)((next - updated + 1) * sizeof(wchar_t)));
        changed = status == ERROR_SUCCESS;
    }
done:
    if (key) RegCloseKey(key);
    free(updated);
    free(old);
    free(bin);
    if (status != ERROR_SUCCESS) {
        SetLastError(status);
        return fail("update user Path");
    }
    if (changed)
        SendMessageTimeoutW(HWND_BROADCAST, WM_SETTINGCHANGE, 0, (LPARAM)L"Environment",
                            SMTO_ABORTIFHUNG, 1000, NULL);
    return changed;
#else
    (void)directory;
    return -1;
#endif
}
